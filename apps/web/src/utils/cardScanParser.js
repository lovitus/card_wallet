import { bankList, cardLevelGroups, countryData } from '@/config/referenceData'
import { cardOrganization } from '@/utils/cardBrand'
import { matchIssuer, normalizeIssuer } from '@/utils/walletLogoCatalog'

const OCR_DIGIT_MAP = {
  O: '0',
  o: '0',
  Q: '0',
  D: '0',
  U: '0',
  I: '1',
  l: '1',
  '|': '1',
  '!': '1',
  Z: '2',
  z: '2',
  S: '5',
  s: '5',
  G: '6',
  b: '6',
  B: '8'
}

const COUNTRY_DEFAULT_CURRENCY = {
  中国: 'CNY',
  香港特别行政区: 'HKD',
  澳门特别行政区: 'MOP',
  台湾: 'TWD',
  美国: 'USD',
  英国: 'GBP',
  新加坡: 'SGD',
  日本: 'JPY',
  韩国: 'KRW',
  澳大利亚: 'AUD',
  加拿大: 'CAD',
  瑞士: 'CHF',
  德国: 'EUR',
  法国: 'EUR',
  意大利: 'EUR',
  西班牙: 'EUR',
  荷兰: 'EUR',
  马来西亚: 'MYR',
  泰国: 'THB'
}

const ISSUER_COUNTRY_HINTS = {
  CN: '中国',
  HK: '香港特别行政区',
  MO: '澳门特别行政区',
  TW: '台湾',
  US: '美国',
  GB: '英国',
  UK: '英国',
  SG: '新加坡',
  JP: '日本',
  KR: '韩国',
  AU: '澳大利亚',
  CA: '加拿大',
  DE: '德国',
  FR: '法国',
  CH: '瑞士',
  MY: '马来西亚',
  TH: '泰国'
}

export function isValidLuhn(digits) {
  const clean = String(digits || '').replace(/\D/g, '')
  if (clean.length < 13 || clean.length > 19) return false
  if (/^(\d)\1+$/.test(clean)) return false
  let sum = 0
  let doubleDigit = false
  for (let i = clean.length - 1; i >= 0; i -= 1) {
    let digit = clean.charCodeAt(i) - 48
    if (doubleDigit) {
      digit *= 2
      if (digit > 9) digit -= 9
    }
    sum += digit
    doubleDigit = !doubleDigit
  }
  return sum % 10 === 0
}

/**
 * 仅在数字候选片段内执行凸印字体 OCR 易混字符纠错，绝不污染银行名或 VALID THRU 标签文本
 */
export function disambiguateOcrDigits(token) {
  let substitutions = 0
  let digits = ''
  for (const ch of String(token || '')) {
    if (ch >= '0' && ch <= '9') {
      digits += ch
    } else if (Object.hasOwn(OCR_DIGIT_MAP, ch)) {
      digits += OCR_DIGIT_MAP[ch]
      substitutions += 1
    } else if (ch === ' ' || ch === '-' || ch === '·' || ch === '•') {
      continue
    } else {
      return null
    }
  }
  return digits ? { digits, substitutions } : null
}

/**
 * 将带空间坐标的检测块按 Y 行聚类 + X 从左到右排序，避免多框垂直乱序
 */
export function orderOcrObservations(observations = []) {
  if (!Array.isArray(observations) || observations.length === 0) return []
  const items = observations
    .map((entry) => {
      if (typeof entry === 'string') {
        return { text: entry.trim(), box: null }
      }
      const text = String(entry?.rawValue ?? entry?.text ?? '').trim()
      const box = entry?.boundingBox || null
      return { text, box }
    })
    .filter(item => item.text)

  if (!items.some(item => item.box && Number.isFinite(item.box.y))) {
    return items.flatMap(item => item.text.split(/\r?\n/).map(line => line.trim()).filter(Boolean))
  }

  const withCoords = items.map(item => {
    const x = Number(item.box?.x ?? 0)
    const y = Number(item.box?.y ?? 0)
    const h = Math.max(8, Number(item.box?.height ?? 16))
    return { text: item.text, x, centerY: y + h / 2, h }
  }).sort((a, b) => a.centerY - b.centerY || a.x - b.x)

  const rows = []
  for (const item of withCoords) {
    const targetRow = rows.find(row => Math.abs(row.centerY - item.centerY) <= Math.max(row.avgH, item.h) * 0.55)
    if (targetRow) {
      targetRow.items.push(item)
      targetRow.centerY = (targetRow.centerY * (targetRow.items.length - 1) + item.centerY) / targetRow.items.length
      targetRow.avgH = Math.max(targetRow.avgH, item.h)
    } else {
      rows.push({ centerY: item.centerY, avgH: item.h, items: [item] })
    }
  }

  return rows
    .sort((a, b) => a.centerY - b.centerY)
    .map(row => row.items.sort((a, b) => a.x - b.x).map(i => i.text).join(' '))
    .flatMap(line => line.split(/\r?\n/).map(part => part.trim()).filter(Boolean))
}

function scoreCardNumberCandidate(digits, substitutions = 0) {
  if (digits.length < 13 || digits.length > 19) return -1
  const luhn = isValidLuhn(digits)
  const network = cardOrganization({ cardNumber: digits })
  let score = 0
  if (luhn) score += 120
  if (network !== 'other') score += 45
  if (network === 'amex' && digits.length === 15) score += 20
  if (['visa', 'mastercard', 'unionpay', 'jcb', 'discover'].includes(network) && digits.length === 16) score += 18
  if (network === 'unionpay' && digits.length === 19) score += 16
  score -= substitutions * 12
  // 无 Luhn 且过多字符替换的伪数字直接丢弃
  if (!luhn && (substitutions > 1 || network === 'other')) return -1
  return score
}

export function extractCardNumberCandidates(lines = []) {
  const candidates = new Map()
  const addCandidate = (digits, substitutions) => {
    const score = scoreCardNumberCandidate(digits, substitutions)
    if (score < 0) return
    const prev = candidates.get(digits)
    if (!prev || score > prev.score) {
      candidates.set(digits, {
        digits,
        formatted: formatScannedCardNumber(digits),
        luhn: isValidLuhn(digits),
        network: cardOrganization({ cardNumber: digits }),
        substitutions,
        score
      })
    }
  }

  const normalizedLines = lines.map(line => String(line || '').trim()).filter(Boolean)
  for (let lineIdx = 0; lineIdx < normalizedLines.length; lineIdx += 1) {
    const line = normalizedLines[lineIdx]
    // 提取一行中连续的数字/易混字符块（支持 4-4-4-4, 4-6-5 Amex, 或连写 13-19 位）
    const tokens = (line.match(/[0-9OoQDUIl|!ZzSsGbB]{2,19}/g) || [])
      .map(raw => ({ raw, converted: disambiguateOcrDigits(raw) }))
      .filter(item => item.converted && item.converted.digits.length >= 2)

    for (let start = 0; start < tokens.length; start += 1) {
      let combined = ''
      let subs = 0
      for (let end = start; end < tokens.length && end < start + 5; end += 1) {
        combined += tokens[end].converted.digits
        subs += tokens[end].converted.substitutions
        if (combined.length >= 13 && combined.length <= 19) {
          addCandidate(combined, subs)
        }
        if (combined.length > 19) break
      }
    }

    // 竖版卡面（Apple Card / 现代双面卡）常将 4组4位分4行排列
    if (tokens.length === 1 && tokens[0].converted.digits.length === 4) {
      let verticalDigits = tokens[0].converted.digits
      let verticalSubs = tokens[0].converted.substitutions
      for (let next = lineIdx + 1; next < Math.min(normalizedLines.length, lineIdx + 4); next += 1) {
        const nextTokens = (normalizedLines[next].match(/[0-9OoQDUIl|!ZzSsGbB]{3,6}/g) || [])
          .map(raw => disambiguateOcrDigits(raw))
          .filter(Boolean)
        if (nextTokens.length !== 1) break
        verticalDigits += nextTokens[0].digits
        verticalSubs += nextTokens[0].substitutions
        if (verticalDigits.length >= 15 && verticalDigits.length <= 19) {
          addCandidate(verticalDigits, verticalSubs)
        }
      }
    }
  }

  return [...candidates.values()].sort((a, b) => b.score - a.score)
}

export function formatScannedCardNumber(digits) {
  const clean = String(digits || '').replace(/\D/g, '').slice(0, 19)
  if (!clean) return ''
  if (clean.length === 15 && (clean.startsWith('34') || clean.startsWith('37'))) {
    return `${clean.slice(0, 4)} ${clean.slice(4, 10)} ${clean.slice(10)}`
  }
  return (clean.match(/\d{1,4}/g) || [clean]).join(' ')
}

const THRU_LABEL_RE = /(?:VALID\s*THRU|GOOD\s*THRU|THRU|EXP(?:IRES|IRY)?|UNTIL|有效期至|到期)/i
const FROM_LABEL_RE = /(?:VALID\s*FROM|MEMBER\s*SINCE|SINCE|生效|发卡)/i

export function extractExpiryDate(lines = []) {
  const candidates = []
  const normalizedLines = lines.map(line => String(line || '').trim()).filter(Boolean)

  const recordCandidate = (month, yearRaw, weight, monthIndex) => {
    if (!Number.isInteger(month) || month < 1 || month > 12) return
    const year4 = yearRaw < 100 ? 2000 + yearRaw : yearRaw
    if (year4 < 2018 || year4 > 2048) return
    const formatted = `${String(month).padStart(2, '0')}/${String(year4 % 100).padStart(2, '0')}`
    candidates.push({ formatted, monthIndex: monthIndex ?? (year4 * 12 + month), weight })
  }

  normalizedLines.forEach((line, idx) => {
    const prevLine = idx > 0 ? normalizedLines[idx - 1] : ''
    const context = `${prevLine} ${line}`
    const hasThru = THRU_LABEL_RE.test(line) || (!FROM_LABEL_RE.test(line) && THRU_LABEL_RE.test(prevLine))
    const hasFrom = FROM_LABEL_RE.test(line)

    // 先处理同一行同时存在 VALID FROM MM/YY 与 VALID THRU MM/YY 的常见版式
    const inlineDates = [...line.matchAll(/(?<![0-9])([01OoIl]?\d)\s*[/.-]\s*(20\d{2}|\d{2})(?![0-9])/g)]
    if (inlineDates.length > 0) {
      inlineDates.forEach((match, mIdx) => {
        const prefix = line.slice(Math.max(0, (match.index || 0) - 24), match.index || 0)
        const monthConverted = disambiguateOcrDigits(match[1])
        if (!monthConverted) return
        const month = Number(monthConverted.digits)
        const year = Number(match[2])
        let weight = 10
        if (THRU_LABEL_RE.test(prefix)) weight += 60
        else if (FROM_LABEL_RE.test(prefix)) weight -= 60
        else if (hasThru && inlineDates.length === 1) weight += 45
        else if (hasFrom && inlineDates.length === 1) weight -= 45
        else if (inlineDates.length >= 2 && mIdx === inlineDates.length - 1) weight += 25
        recordCandidate(month, year, weight)
      })
      return
    }

    // YYYY-MM 格式
    for (const match of line.matchAll(/(?<![0-9])(20[2-4]\d)\s*[-/]\s*(0[1-9]|1[0-2])(?![0-9])/g)) {
      const year = Number(match[1])
      const month = Number(match[2])
      recordCandidate(month, year, hasThru ? 50 : hasFrom ? -40 : 12)
    }

    // 凸印斜杠 '/' 被误识别为 '1' 的 5 位数字（如 VALID THRU 08129 -> 08/29）
    if (THRU_LABEL_RE.test(context)) {
      for (const match of line.matchAll(/(?<![0-9])(0[1-9]|1[0-2])1(2[4-9]|3\d|4[0-5])(?![0-9])/g)) {
        recordCandidate(Number(match[1]), Number(match[2]), 28)
      }
    }
  })

  if (candidates.length === 0) return ''
  candidates.sort((a, b) => b.weight - a.weight || b.monthIndex - a.monthIndex)
  return candidates[0].formatted
}

function inferCountryFromIssuerId(issuerId = '') {
  const parts = String(issuerId).toUpperCase().split('_')
  // e.g. wallet_issuer_cmb -> CN check or country suffix like _hk / _us
  const last = parts[parts.length - 1]
  if (ISSUER_COUNTRY_HINTS[last]) return ISSUER_COUNTRY_HINTS[last]
  return ''
}

const HSBC_INDEX = bankList.findIndex(item => item.code === 'HSBC')
const US_BANK_CODES = new Set(['JPMC', 'BOFA', 'WELLSFARGO', 'USBANK', 'CAPITALONE', 'PNC', 'TRUIST', 'AMEX', 'DISCOVER', 'CITI', 'GS', 'MS', 'SOFI', 'SCHWAB', 'FIDELITY', 'ALLY', 'EWB'])
const HK_BANK_CODES = new Set(['HANGSENG', 'BOCHK', 'BEA', 'ZABANK', 'WLB', 'MOX', 'DAHSING', 'NCB', 'WELAB', 'LIVI', 'AIRSTAR', 'ANTBANK', 'SHACOM', 'CHB-HK', 'ICBC-ASIA', 'CCB-ASIA', 'BOCOM-HK', 'CNCBI', 'FUBON-HK', 'CHIYU', 'PBHK', 'FUSIONBANK', 'PAOBANK'])
const SG_BANK_CODES = new Set(['DBS', 'OCBC', 'UOB'])
const CA_BANK_CODES = new Set(['RBC', 'TD', 'SCOTIA', 'BMO', 'CIBC', 'NBC', 'TANGERINE', 'SIMPLII', 'EQBANK'])
const UK_BANK_CODES = new Set(['BARCLAYS', 'LLOYDS', 'NATWEST', 'SANTANDER-UK', 'NATIONWIDE', 'HALIFAX', 'MONZO', 'STARLING'])

function inferCountryForBankEntry(bankEntry, index = -1) {
  const code = String(bankEntry?.code || '').toUpperCase()
  if (US_BANK_CODES.has(code) || code.endsWith('-US')) return '美国'
  if (HK_BANK_CODES.has(code) || code.endsWith('-HK')) return '香港特别行政区'
  if (code.endsWith('-MO') || ['BNU', 'BCM', 'LIB'].includes(code)) return '澳门特别行政区'
  if (code.endsWith('-TW') || ['CTBC', 'CUB', 'MEGA', 'ESUN', 'TAISHIN', 'BOT', 'HNCB', 'TCB', 'SINOPAC'].includes(code)) return '台湾'
  if (SG_BANK_CODES.has(code)) return '新加坡'
  if (CA_BANK_CODES.has(code)) return '加拿大'
  if (UK_BANK_CODES.has(code)) return '英国'
  if (HSBC_INDEX > 0 && index >= 0 && index < HSBC_INDEX) return '中国'
  return ''
}

export function detectBankAndMetadata(lines = [], cardNumber = '') {
  const fullText = lines.join('\n')
  const lowerText = fullText.toLowerCase()
  const normalizedFull = normalizeIssuer(fullText)

  let detectedBank = ''
  let detectedBankIndex = -1
  let detectedBankEntry = null
  let detectedCountry = ''

  // 1. 显式国家/地区关键词匹配
  for (const country of countryData) {
    const tokens = [country.value, country.englishName, ...(country.aliases || [])]
      .map(t => String(t || '').trim().toLowerCase())
      .filter(t => t.length >= 3 || /[^\x00-\x7F]/.test(t))
    if (tokens.some(token => lowerText.includes(token))) {
      detectedCountry = country.value
      break
    }
  }

  // 2. 匹配 referenceData 银行名/英文名/别名与离线品牌库
  let bestBankWeight = 0
  bankList.forEach((bank, idx) => {
    const candidates = [bank.value, bank.englishName, ...(bank.aliases || [])]
      .map(v => String(v || '').trim())
      .filter(Boolean)
    for (const term of candidates) {
      const lowerTerm = term.toLowerCase()
      const isShortAscii = /^[a-z0-9]+$/i.test(term) && term.length <= 4
      const matched = isShortAscii
        ? new RegExp(`\\b${lowerTerm}\\b`, 'i').test(fullText)
        : (lowerTerm.length >= 2 && (lowerText.includes(lowerTerm) || (term.length >= 3 && normalizedFull.includes(normalizeIssuer(term)))))
      if (matched) {
        const weight = term.length + (term === bank.value ? 20 : 0)
        if (weight > bestBankWeight) {
          bestBankWeight = weight
          detectedBank = bank.value
          detectedBankEntry = bank
          detectedBankIndex = idx
        }
      }
    }
  })

  if (!detectedBank) {
    for (const line of lines) {
      const issuer = matchIssuer(line, detectedCountry)
      if (issuer?.name) {
        const refIdx = bankList.findIndex(item => normalizeIssuer(item.value) === normalizeIssuer(issuer.name))
        if (refIdx >= 0) {
          detectedBank = bankList[refIdx].value
          detectedBankEntry = bankList[refIdx]
          detectedBankIndex = refIdx
        } else {
          detectedBank = issuer.name
        }
        if (!detectedCountry) detectedCountry = inferCountryFromIssuerId(issuer.id)
        break
      }
    }
  }

  if (detectedBank && !detectedCountry) {
    const fromEntry = detectedBankEntry ? inferCountryForBankEntry(detectedBankEntry, detectedBankIndex) : ''
    if (fromEntry) {
      detectedCountry = fromEntry
    } else {
      const issuer = matchIssuer(detectedBank)
      detectedCountry = inferCountryFromIssuerId(issuer?.id)
    }
  }

  // 3. 卡类别（储蓄卡 vs 信用卡）
  const isDebit = /\bdebit\b|储蓄卡|儲蓄卡|借记卡|借記卡/i.test(fullText)
  const cardCategory = isDebit ? 'debit' : 'credit'

  // 4. 卡组织与等级推断
  const network = cardOrganization({ cardNumber, level: fullText })
  const networkGroupMap = {
    visa: 'VISA',
    mastercard: 'MasterCard',
    unionpay: '银联',
    amex: '美国运通',
    jcb: 'JCB',
    discover: 'Discover',
    diners: 'Diners Club'
  }
  let detectedLevel = ''
  const groupName = networkGroupMap[network]
  const group = cardLevelGroups.find(item => item.value === groupName)
  if (group) {
    const tierRules = [
      [/centurion|黑金|百夫长/i, ['黑金', '百夫长']],
      [/world\s*elite|世界之极/i, ['世界之极']],
      [/infinite|无限/i, ['无限']],
      [/diamond|黑钻|钻石/i, ['钻石', '黑钻']],
      [/signature|御玺/i, ['御玺']],
      [/world|世界/i, ['世界']],
      [/platinum|白金/i, ['白金']],
      [/titanium|钛金/i, ['钛金']],
      [/gold|金卡/i, ['金卡']]
    ]
    for (const [pattern, labels] of tierRules) {
      if (pattern.test(fullText)) {
        const matchedTier = group.levels.find(lvl => labels.some(lbl => lvl.value.includes(lbl)))
        if (matchedTier) {
          detectedLevel = `${group.value}-${matchedTier.value}`
          break
        }
      }
    }
  }

  const detectedCurrency = detectedCountry ? (COUNTRY_DEFAULT_CURRENCY[detectedCountry] || '') : ''

  return {
    bank: detectedBank,
    country: detectedCountry,
    type: detectedCurrency,
    cardCategory,
    level: detectedLevel,
    network
  }
}

export function parseCardScanText(input) {
  const lines = Array.isArray(input)
    ? orderOcrObservations(input)
    : String(input || '').split(/\r?\n/).map(line => line.trim()).filter(Boolean)

  const numberCandidates = extractCardNumberCandidates(lines)
  const bestNumber = numberCandidates[0] || null
  const valid = extractExpiryDate(lines)
  const meta = detectBankAndMetadata(lines, bestNumber?.digits || '')

  return {
    cardNumber: bestNumber ? bestNumber.formatted : '',
    rawDigits: bestNumber ? bestNumber.digits : '',
    luhnValid: Boolean(bestNumber?.luhn),
    numberCandidates,
    valid,
    bank: meta.bank,
    country: meta.country,
    type: meta.type,
    cardCategory: meta.cardCategory,
    level: meta.level,
    network: bestNumber?.network && bestNumber.network !== 'other' ? bestNumber.network : meta.network,
    lines
  }
}

/**
 * 多帧投票共识：实时摄像头连续帧中对 Luhn 通过卡号、有效期与发卡行做多数表决
 */
export function mergeMultiFrameScanResults(frames = []) {
  if (!Array.isArray(frames) || frames.length === 0) return null
  const panVotes = new Map()
  const expiryVotes = new Map()
  const bankVotes = new Map()

  for (const frame of frames) {
    if (!frame) continue
    if (frame.rawDigits) {
      const entry = panVotes.get(frame.rawDigits) || { count: 0, frame }
      entry.count += frame.luhnValid ? 2 : 1
      panVotes.set(frame.rawDigits, entry)
    }
    if (frame.valid) {
      expiryVotes.set(frame.valid, (expiryVotes.get(frame.valid) || 0) + 1)
    }
    if (frame.bank) {
      bankVotes.set(frame.bank, (bankVotes.get(frame.bank) || 0) + 1)
    }
  }

  const topPan = [...panVotes.entries()].sort((a, b) => b[1].count - a[1].count)[0]
  const topExpiry = [...expiryVotes.entries()].sort((a, b) => b[1] - a[1])[0]
  const topBank = [...bankVotes.entries()].sort((a, b) => b[1] - a[1])[0]
  const base = topPan?.[1]?.frame || frames[frames.length - 1]

  return {
    ...base,
    consensusReached: Boolean(topPan && topPan[1].frame.luhnValid && topPan[1].count >= 4),
    valid: topExpiry ? topExpiry[0] : base.valid,
    bank: topBank ? topBank[0] : base.bank
  }
}

export function isNativeTextDetectorAvailable() {
  return typeof globalThis !== 'undefined' && typeof globalThis.TextDetector === 'function'
}

/**
 * 在支持浏览器原生离线 TextDetector 时执行双通道（原图 + 对比度增强）卡片文字检测，零外部网络请求
 */
export async function detectCardFromImageSource(source) {
  if (!isNativeTextDetectorAvailable() || !source) {
    return { supported: false, parsed: parseCardScanText([]) }
  }
  try {
    const detector = new globalThis.TextDetector()
    const rawDetections = await detector.detect(source)
    const primary = parseCardScanText(rawDetections)
    if (primary.luhnValid && primary.valid) {
      return { supported: true, parsed: primary }
    }

    // 对比度增强通道：提升浅色金属压印卡号可读性
    if (typeof document !== 'undefined' && (source.width || source.videoWidth || source.naturalWidth)) {
      const w = source.videoWidth || source.naturalWidth || source.width
      const h = source.videoHeight || source.naturalHeight || source.height
      if (w > 0 && h > 0) {
        const canvas = document.createElement('canvas')
        const scale = Math.min(1, 1280 / Math.max(w, h))
        canvas.width = Math.max(1, Math.round(w * scale))
        canvas.height = Math.max(1, Math.round(h * scale))
        const ctx = canvas.getContext('2d')
        if (ctx) {
          ctx.filter = 'grayscale(100%) contrast(165%)'
          ctx.drawImage(source, 0, 0, canvas.width, canvas.height)
          const enhancedDetections = await detector.detect(canvas)
          const enhanced = parseCardScanText([...rawDetections, ...enhancedDetections])
          return { supported: true, parsed: enhanced.rawDigits ? enhanced : primary }
        }
      }
    }
    return { supported: true, parsed: primary }
  } catch {
    return { supported: false, parsed: parseCardScanText([]) }
  }
}
