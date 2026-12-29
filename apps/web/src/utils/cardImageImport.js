import { CARD_IMAGE_SIDES, dataUrlByteSize, normalizeCardImageSide } from './cardImageDisplay'

export { CARD_IMAGE_SIDES }

export const IMAGE_LIMITS = Object.freeze({
  count: 20,
  inputBytes: 10 * 1024 * 1024,
  storedBytes: 2 * 1024 * 1024,
  edge: 1600
})

export const SCAN_IMAGE_LIMITS = Object.freeze({
  edge: 720,
  quality: 0.68,
  storedBytes: 262144,
  aspectRatio: 1.586
})

export const canAppendImages = (existing, incoming) =>
  Number.isInteger(existing) &&
  Number.isInteger(incoming) &&
  incoming > 0 &&
  existing >= 0 &&
  existing + incoming <= IMAGE_LIMITS.count

export const validateImageInput = file => {
  if (
    !file ||
    !['image/jpeg', 'image/png', 'image/webp', 'image/gif'].includes(file.type) ||
    file.size <= 0 ||
    file.size > IMAGE_LIMITS.inputBytes
  ) {
    throw new Error('请使用不超过10MB的JPEG、PNG、WebP或GIF图片')
  }
}

function encodeCanvasWithinBytes(canvas, initialQuality, maxBytes) {
  let quality = initialQuality
  let data = canvas.toDataURL('image/jpeg', quality)
  while (dataUrlByteSize(data) > maxBytes && quality > 0.36) {
    quality = Math.max(0.35, Number((quality - 0.12).toFixed(2)))
    data = canvas.toDataURL('image/jpeg', quality)
  }
  return data
}

async function resolveDrawableSource(input) {
  if (!input) throw new Error('图片源无效')
  if (typeof HTMLCanvasElement !== 'undefined' && input instanceof HTMLCanvasElement) {
    return { drawable: input, width: input.width, height: input.height, close: () => {} }
  }
  if (typeof HTMLVideoElement !== 'undefined' && input instanceof HTMLVideoElement) {
    const width = input.videoWidth || input.width
    const height = input.videoHeight || input.height
    if (!width || !height) throw new Error('摄像头画面尚未就绪')
    return { drawable: input, width, height, close: () => {} }
  }
  if (typeof HTMLImageElement !== 'undefined' && input instanceof HTMLImageElement) {
    return { drawable: input, width: input.naturalWidth || input.width, height: input.naturalHeight || input.height, close: () => {} }
  }
  if (typeof ImageBitmap !== 'undefined' && input instanceof ImageBitmap) {
    return { drawable: input, width: input.width, height: input.height, close: () => {} }
  }
  if (typeof input === 'string') {
    const img = await new Promise((resolve, reject) => {
      const el = new Image()
      el.onload = () => resolve(el)
      el.onerror = () => reject(new Error('图片解码失败'))
      el.src = input
    })
    return { drawable: img, width: img.naturalWidth || img.width, height: img.naturalHeight || img.height, close: () => {} }
  }
  const bitmap = await createImageBitmap(input)
  return { drawable: bitmap, width: bitmap.width, height: bitmap.height, close: () => bitmap.close() }
}

export async function importCardImage(file) {
  validateImageInput(file)
  // Browser decoding applies EXIF orientation. close() releases its backing pixels.
  const bitmap = await createImageBitmap(file)
  try {
    const scale = Math.min(1, IMAGE_LIMITS.edge / Math.max(bitmap.width, bitmap.height))
    const canvas = document.createElement('canvas')
    canvas.width = Math.max(1, Math.round(bitmap.width * scale))
    canvas.height = Math.max(1, Math.round(bitmap.height * scale))
    const context = canvas.getContext('2d')
    if (!context) throw new Error('图片处理暂不可用')
    context.fillStyle = '#fff'
    context.fillRect(0, 0, canvas.width, canvas.height)
    context.drawImage(bitmap, 0, 0, canvas.width, canvas.height)
    const data = canvas.toDataURL('image/jpeg', 0.84)
    if (dataUrlByteSize(data) > IMAGE_LIMITS.storedBytes) {
      throw new Error('压缩后的图片仍过大，请选择较小的图片')
    }
    return {
      id: crypto.randomUUID(),
      mimeType: 'image/jpeg',
      data,
      createdAt: Date.now(),
      source: 'web_upload',
      name: file.name
    }
  } finally {
    bitmap.close()
  }
}

/**
 * 扫描时自动保存标准卡面比例（1.586:1）或原比例低分辨率快照（720px, JPEG 0.68, <=256KB）
 */
export async function importLowResScanImage(input, { side, name = 'scan_lowres.jpg', cropToCardAspect = false } = {}) {
  if (input && typeof File !== 'undefined' && input instanceof File) {
    validateImageInput(input)
  }
  const resolved = await resolveDrawableSource(input)
  try {
    let sx = 0
    let sy = 0
    let sw = resolved.width
    let sh = resolved.height

    if (cropToCardAspect && sw > 0 && sh > 0) {
      const targetAspect = SCAN_IMAGE_LIMITS.aspectRatio
      const currentAspect = sw / sh
      if (currentAspect > targetAspect) {
        const nextW = sh * targetAspect
        sx = (sw - nextW) / 2
        sw = nextW
      } else {
        const nextH = sw / targetAspect
        sy = (sh - nextH) / 2
        sh = nextH
      }
      // 保留中间 88% 取景引导框区域（与取景框对齐）
      const insetX = sw * 0.06
      const insetY = sh * 0.06
      sx += insetX
      sy += insetY
      sw -= insetX * 2
      sh -= insetY * 2
    }

    const scale = Math.min(1, SCAN_IMAGE_LIMITS.edge / Math.max(sw, sh))
    const canvas = document.createElement('canvas')
    canvas.width = Math.max(1, Math.round(sw * scale))
    canvas.height = Math.max(1, Math.round(sh * scale))
    const context = canvas.getContext('2d')
    if (!context) throw new Error('图片处理暂不可用')
    context.fillStyle = '#111827'
    context.fillRect(0, 0, canvas.width, canvas.height)
    context.drawImage(resolved.drawable, sx, sy, sw, sh, 0, 0, canvas.width, canvas.height)
    const data = encodeCanvasWithinBytes(canvas, SCAN_IMAGE_LIMITS.quality, SCAN_IMAGE_LIMITS.storedBytes)
    if (dataUrlByteSize(data) > SCAN_IMAGE_LIMITS.storedBytes) {
      throw new Error('扫描快照体积超出限制')
    }
    const normalizedSide = normalizeCardImageSide(side)
    return {
      id: crypto.randomUUID(),
      mimeType: 'image/jpeg',
      data,
      createdAt: Date.now(),
      source: 'scan_lowres',
      name: name || 'scan_lowres.jpg',
      ...(normalizedSide ? { side: normalizedSide } : {})
    }
  } finally {
    resolved.close()
  }
}

/**
 * 零依赖 Canvas 卡面正/反面裁剪导出（默认锁定 1.586:1 ISO/IEC 7810 ID-1 比例）
 * @param {string|Blob|HTMLImageElement} input
 * @param {Object} transform - { zoom: number, offsetX: number, offsetY: number, rotation: 0|90|180|270, viewportWidth: number, viewportHeight: number }
 * @param {'front'|'back'} side
 * @param {string} name
 */
export async function renderCroppedCardImage(input, transform = {}, side = 'front', name = '') {
  const resolved = await resolveDrawableSource(input)
  try {
    const normalizedSide = normalizeCardImageSide(side) || 'front'
    const rotation = ((Number(transform.rotation) || 0) % 360 + 360) % 360
    const zoom = Math.max(1, Math.min(6, Number(transform.zoom) || 1))
    const offsetX = Number(transform.offsetX) || 0
    const offsetY = Number(transform.offsetY) || 0
    const vpW = Math.max(1, Number(transform.viewportWidth) || 380)
    const vpH = Math.max(1, Number(transform.viewportHeight) || Math.round(vpW / SCAN_IMAGE_LIMITS.aspectRatio))

    const swapped = rotation === 90 || rotation === 270
    const rotW = swapped ? resolved.height : resolved.width
    const rotH = swapped ? resolved.width : resolved.height

    // Base cover scale so zoom=1 fills the 1.586:1 viewport completely
    const baseCoverScale = Math.max(vpW / rotW, vpH / rotH)
    const outW = 1080
    const outH = Math.round(outW / (vpW / vpH))
    const exportRatio = outW / vpW

    const canvas = document.createElement('canvas')
    canvas.width = outW
    canvas.height = outH
    const ctx = canvas.getContext('2d')
    if (!ctx) throw new Error('图片裁剪暂不可用')

    ctx.fillStyle = '#0f172a'
    ctx.fillRect(0, 0, outW, outH)
    ctx.save()
    ctx.translate(outW / 2 + offsetX * exportRatio, outH / 2 + offsetY * exportRatio)
    ctx.rotate((rotation * Math.PI) / 180)
    const drawScale = baseCoverScale * zoom * exportRatio
    ctx.scale(drawScale, drawScale)
    ctx.drawImage(resolved.drawable, -resolved.width / 2, -resolved.height / 2, resolved.width, resolved.height)
    ctx.restore()

    const data = encodeCanvasWithinBytes(canvas, 0.84, IMAGE_LIMITS.storedBytes)
    return {
      id: crypto.randomUUID(),
      mimeType: 'image/jpeg',
      data,
      createdAt: Date.now(),
      source: 'web_crop',
      name: name || (normalizedSide === 'back' ? '卡片背面.jpg' : '卡片正面.jpg'),
      side: normalizedSide
    }
  } finally {
    resolved.close()
  }
}
