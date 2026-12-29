import { calculateCurrentInterestFreeDays } from './dateCalculator'
import { cardOrganization, cardOrganizationName, cardOrganizationSearchKeywords } from './cardBrand'

export const sortOptions = [
  ['manual', '手动排序（默认）', 'Manual Order (Default)'],
  ['addedTime', '添加时间：从新到旧', 'Added Time: Newest'],
  ['added-asc', '添加时间：从旧到新', 'Added Time: Oldest'],
  ['country-asc', '按国家/地区排序', 'Country / Region'],
  ['fee-desc', '年费金额：从高到低', 'Annual Fee: High to Low'],
  ['fee-asc', '年费金额：从低到高', 'Annual Fee: Low to High'],
  ['expiry-asc', '过期时间：从近到远', 'Expiry Date: Soonest'],
  ['expiry-desc', '过期时间：从远到近', 'Expiry Date: Latest'],
  ['limit-desc', '额度：从高到低', 'Limit: High to Low'],
  ['limit-asc', '额度：从低到高', 'Limit: Low to High'],
  ['interest-desc', '免息期：从长到短', 'Interest-Free: Longest'],
  ['interest-asc', '免息期：从短到长', 'Interest-Free: Shortest'],
  ['modifyTime', '最近修改时间', 'Last Modified'],
  ['annualFee', '下次年费时间', 'Next Annual Fee Date']
]

export function normalizeSortMode(mode) {
  if (!mode || mode === 'default') return 'manual'
  return sortOptions.some(([key]) => key === mode) ? mode : 'manual'
}

export function cardSearchText(card) {
  const organization = cardOrganization(card)
  return [
    card.bank,
    card.alias,
    card.cardNumber,
    card.level,
    card.type,
    card.country,
    card.equity,
    card.remark,
    card.limit ?? 0,
    card.cardCategory === 'debit' ? '储蓄卡 儲蓄卡 debit' : '信用卡 credit',
    card.isInitialScan === true ? '初始扫描 初始掃描 initial scan' : '',
    cardOrganizationName(organization),
    cardOrganizationSearchKeywords(organization)
  ].map(value => String(value ?? '')).join('\n').toLowerCase()
}

export function matchesCard(card, query, index = cardSearchText(card)) {
  const text = String(query ?? '').trim().toLowerCase()
  if (!text) return true
  const compact = text.replace(/[\s-]/g, '')
  if (!compact) return false
  return index.includes(text) || (/^[0-9]+$/.test(compact) && String(card.cardNumber ?? '').replace(/[\s-]/g, '').includes(compact))
}

const compare = (a, b) => (a < b ? -1 : a > b ? 1 : 0)

const validSortOrder = (card) => {
  const raw = card?.sortOrder
  if (raw === null || raw === undefined || raw === '') return null
  const num = Number(raw)
  return Number.isFinite(num) ? Math.trunc(num) : null
}

const cardAddedAt = (card) => {
  const rawCreated = card?.createdAt
  if (rawCreated !== null && rawCreated !== undefined && rawCreated !== '') {
    const created = Number(rawCreated)
    if (Number.isFinite(created) && created > 0) return created
  }
  const modified = Number(card?.lastModifyTime)
  return Number.isFinite(modified) ? modified : 0
}

const effectiveAnnualFee = (card) => {
  if (card?.cardCategory === 'debit' || String(card?.isQualified ?? '') === '3') return 0
  const fee = Number(card?.annualFee)
  return Number.isFinite(fee) && fee > 0 ? fee : 0
}

export function parseExpiryMonthIndex(valid) {
  const trimmed = String(valid ?? '').trim()
  if (!trimmed) return null
  let year = 0
  let month = 0
  const slashMatch = trimmed.match(/^(\d{1,2})\s*\/\s*(\d{2}|\d{4})$/)
  if (slashMatch) {
    month = Number(slashMatch[1])
    const yearText = slashMatch[2]
    year = yearText.length === 2 ? 2000 + Number(yearText) : Number(yearText)
  } else {
    const dashMatch = trimmed.match(/^(\d{4})-(\d{1,2})(?:-\d{1,2})?$/)
    if (!dashMatch) return null
    year = Number(dashMatch[1])
    month = Number(dashMatch[2])
  }
  if (!Number.isInteger(month) || month < 1 || month > 12 || !Number.isInteger(year)) return null
  return year * 12 + month
}

const compareDefaultFields = (a, b) => {
  for (const field of ['country', 'bank', 'alias']) {
    const order = compare(String(a?.[field] ?? '').trim(), String(b?.[field] ?? '').trim())
    if (order) return order
  }
  return 0
}

export function sortCards(cards, key = 'manual', today = new Date()) {
  const days = key.startsWith('interest-')
    ? new Map(cards.map(card => [card.id, calculateCurrentInterestFreeDays(card, today)]))
    : null
  const expiryMonths = key.startsWith('expiry-')
    ? new Map(cards.map(card => [card.id, parseExpiryMonthIndex(card.valid)]))
    : null

  return [...cards].sort((a, b) => {
    let order = 0
    if (key.startsWith('limit-')) {
      const left = a.cardCategory === 'debit' ? 0 : Math.max(0, Number(a.limit) || 0)
      const right = b.cardCategory === 'debit' ? 0 : Math.max(0, Number(b.limit) || 0)
      order = key === 'limit-asc' ? left - right : right - left
    } else if (days) {
      const left = days.get(a.id)
      const right = days.get(b.id)
      order = left < 0 && right >= 0 ? 1 : left >= 0 && right < 0 ? -1 : key === 'interest-asc' ? left - right : right - left
    } else if (key === 'modifyTime') {
      order = Number(b.lastModifyTime || 0) - Number(a.lastModifyTime || 0)
    } else if (key === 'annualFee') {
      order = Number(a.nextAnnualFeeCollectionTime || Number.MAX_SAFE_INTEGER) - Number(b.nextAnnualFeeCollectionTime || Number.MAX_SAFE_INTEGER)
    } else if (key === 'addedTime' || key === 'added-asc') {
      const left = cardAddedAt(a)
      const right = cardAddedAt(b)
      order = key === 'added-asc' ? left - right : right - left
    } else if (key === 'country-asc') {
      const leftCountry = String(a.country ?? '').trim()
      const rightCountry = String(b.country ?? '').trim()
      if (!leftCountry && rightCountry) order = 1
      else if (leftCountry && !rightCountry) order = -1
      else order = compare(leftCountry, rightCountry)
      if (!order) order = compare(String(a.bank ?? '').trim(), String(b.bank ?? '').trim())
      if (!order) order = compare(String(a.alias ?? '').trim(), String(b.alias ?? '').trim())
    } else if (key === 'fee-desc' || key === 'fee-asc') {
      const left = effectiveAnnualFee(a)
      const right = effectiveAnnualFee(b)
      order = key === 'fee-asc' ? left - right : right - left
    } else if (expiryMonths) {
      const leftExp = expiryMonths.get(a.id)
      const rightExp = expiryMonths.get(b.id)
      if (leftExp === null && rightExp === null) order = 0
      else if (leftExp === null) order = 1
      else if (rightExp === null) order = -1
      else order = key === 'expiry-desc' ? rightExp - leftExp : leftExp - rightExp
    } else if (key === 'manual' || key === 'default') {
      const leftOrder = validSortOrder(a)
      const rightOrder = validSortOrder(b)
      if (leftOrder !== null && rightOrder !== null) order = leftOrder - rightOrder
      else if (leftOrder !== null) order = -1
      else if (rightOrder !== null) order = 1
      if (!order) order = compareDefaultFields(a, b)
    } else {
      order = compareDefaultFields(a, b)
    }
    return order || compare(String(a.id), String(b.id))
  })
}
