import { futureCardFields } from './cardFutureFields'
import { nowCardTimestamp } from './cardTimestamp'

const SAFE_IMAGE_MIME = /^image\/(?!svg)[a-z0-9.+-]+$/i
const SAFE_DATA_IMAGE_URL = /^data:(image\/[a-z0-9.+-]+);base64,([a-z0-9+/=\s]+)$/i
const URI_SCHEME_PREFIX = /^[a-z][a-z0-9+.-]*:/i
const RAW_BASE64_PATTERN = /^[a-z0-9+/]+={0,2}$/i
const KNOWN_IMAGE_FIELDS = new Set(['id', 'mimeType', 'data', 'createdAt', 'source', 'name', 'side'])

export const CARD_IMAGE_SIDES = Object.freeze(['front', 'back'])

export function normalizeCardImageSide(side) {
  return side === 'front' || side === 'back' ? side : undefined
}

export function normalizeCardImages(value) {
  if (!Array.isArray(value)) return []
  const usedSides = new Set()
  return value
    .map((item, index) => {
      if (typeof item === 'string') {
        const separatorIndex = item.indexOf(';')
        return {
          id: crypto.randomUUID(),
          mimeType: item.startsWith('data:') && separatorIndex > 5 ? item.slice(5, separatorIndex) : 'image/jpeg',
          data: item,
          createdAt: nowCardTimestamp(),
          source: 'legacy',
          name: `card_image_${index + 1}.jpg`
        }
      }
      if (!item || typeof item !== 'object') return null
      const normalizedSide = normalizeCardImageSide(item.side)
      const sideField = normalizedSide && !usedSides.has(normalizedSide)
        ? (usedSides.add(normalizedSide), { side: normalizedSide })
        : {}
      return {
        ...futureCardFields(item, KNOWN_IMAGE_FIELDS),
        id: item.id || crypto.randomUUID(),
        mimeType: item.mimeType || 'image/jpeg',
        data: item.data || '',
        createdAt: Number(item.createdAt) || nowCardTimestamp(),
        source: item.source || 'web_upload',
        name: item.name || '',
        ...sideField
      }
    })
    .filter(item => item?.data)
}

export function assignCardImageSide(images, targetId, side) {
  const normalizedSide = normalizeCardImageSide(side)
  return normalizeCardImages(images).map(item => {
    const next = { ...item }
    if (item.id === targetId) {
      if (normalizedSide) next.side = normalizedSide
      else delete next.side
    } else if (normalizedSide && next.side === normalizedSide) {
      delete next.side
    }
    return next
  })
}

export function upsertCardSideImage(images, newImage, side) {
  const normalizedSide = normalizeCardImageSide(side)
  const cleaned = normalizeCardImages(images).map(item => {
    if (normalizedSide && item.side === normalizedSide) {
      const copy = { ...item }
      delete copy.side
      return copy
    }
    return item
  })
  const entry = { ...newImage }
  if (normalizedSide) entry.side = normalizedSide
  else delete entry.side
  return cleaned.concat(entry)
}

export function findCardImageBySide(images, side) {
  if (!Array.isArray(images) || !images.length) return null
  const normalizedSide = normalizeCardImageSide(side)
  if (!normalizedSide) return null
  for (const item of images) {
    if (item && typeof item === 'object' && item.side === normalizedSide) {
      const src = resolveCardImageSrc(item)
      if (src) return { image: item, src }
    }
  }
  return null
}

export function resolveCardImageSrc(image) {
  const raw = String(typeof image === 'string' ? image : image?.data || '').trim()
  if (!raw) return ''

  if (/^data:/i.test(raw)) {
    const match = raw.match(SAFE_DATA_IMAGE_URL)
    if (!match) return ''
    const mime = match[1].toLowerCase()
    if (!SAFE_IMAGE_MIME.test(mime)) return ''
    const payload = match[2].replace(/\s+/g, '')
    if (!payload || !RAW_BASE64_PATTERN.test(payload)) return ''
    return `data:${mime};base64,${payload}`
  }

  if (URI_SCHEME_PREFIX.test(raw)) {
    return ''
  }

  const compact = raw.replace(/\s+/g, '')
  if (!compact || !RAW_BASE64_PATTERN.test(compact)) {
    return ''
  }

  const explicitMime = typeof image === 'object' ? String(image?.mimeType || '').trim().toLowerCase() : ''
  if (explicitMime && !SAFE_IMAGE_MIME.test(explicitMime)) {
    return ''
  }
  const mime = explicitMime || 'image/jpeg'
  return `data:${mime};base64,${compact}`
}

export function cardImageLabel(image) {
  const name = typeof image === 'object' ? String(image?.name || '').trim() : ''
  if (name) return name
  if (image?.side === 'front') return '卡片正面'
  if (image?.side === 'back') return '卡片背面'
  return '卡片照片'
}

export function dataUrlByteSize(value) {
  const raw = String(value || '')
  const encoded = (raw.includes('base64,') ? raw.split('base64,').pop() : raw).replace(/\s+/g, '')
  if (!encoded) return 0
  const padding = encoded.endsWith('==') ? 2 : encoded.endsWith('=') ? 1 : 0
  return Math.max(0, Math.floor(encoded.length * 3 / 4) - padding)
}

export function formatByteSize(bytes) {
  const value = Math.max(0, Number(bytes) || 0)
  if (value < 1024) return `${value} B`
  if (value < 1024 * 1024) return `${(value / 1024).toFixed(1)} KB`
  if (value < 1024 * 1024 * 1024) return `${(value / 1024 / 1024).toFixed(1)} MB`
  return `${(value / 1024 / 1024 / 1024).toFixed(1)} GB`
}

export function formatImageUploadTime(timestamp) {
  const value = Number(timestamp)
  if (!Number.isFinite(value) || value <= 0) return '未知'
  const date = new Date(value < 1e12 ? value * 1000 : value)
  if (Number.isNaN(date.getTime())) return '未知'
  return date.toLocaleString('zh-CN', {
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    hour12: false
  })
}
