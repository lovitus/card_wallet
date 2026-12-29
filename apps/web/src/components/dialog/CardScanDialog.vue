<template>
  <el-dialog
    v-model="dialogVisible"
    :show-close="false"
    width="680px"
    top="5vh"
    append-to-body
    :close-on-click-modal="false"
    class="cc-scan-dialog mobile-dialog"
  >
    <template #header="{ close }">
      <div class="cc-scan-header">
        <div class="cc-scan-header-left">
          <div class="cc-scan-icon">
            <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" aria-hidden="true">
              <path d="M4 8V6a2 2 0 012-2h2M16 4h2a2 2 0 012 2v2M20 16v2a2 2 0 01-2 2h-2M8 20H6a2 2 0 01-2-2v-2" stroke-linecap="round" />
              <rect x="6" y="8" width="12" height="8" rx="1.6" />
            </svg>
          </div>
          <div>
            <h3 class="cc-scan-title">{{ t('扫描识卡与快速存档', 'Scan Card & Quick Save') }}</h3>
            <p class="cc-scan-sub">{{ t('全程本机离线处理，自动保存低分辨率卡面快照，支持一键存为“初始扫描”', '100% local offline processing with auto-saved low-res card snapshot') }}</p>
          </div>
        </div>
        <button type="button" class="cc-scan-close" :aria-label="t('关闭', 'Close')" @click="close">✕</button>
      </div>
    </template>

    <div class="cc-scan-body" @paste="handlePaste">
      <!-- 拍摄/选图双入口控制条 -->
      <div class="cc-scan-source-bar">
        <el-button
          size="small"
          :type="cameraActive ? 'warning' : 'primary'"
          @click="toggleCamera"
        >
          {{ cameraActive ? t('停止摄像头', 'Stop Camera') : t('开启摄像头扫描', 'Start Camera') }}
        </el-button>
        <el-button v-if="cameraActive" size="small" type="success" @click="captureFromVideo">
          {{ t('立即拍照捕获', 'Capture Frame') }}
        </el-button>
        <el-button size="small" plain @click="triggerFileInput">
          {{ t('选择或拍摄卡面照片', 'Choose / Take Photo') }}
        </el-button>
        <input
          ref="fileInputRef"
          type="file"
          accept="image/*"
          capture="environment"
          class="cc-hidden-file"
          @change="handleFilePicked"
        />
      </div>

      <!-- 1.586:1 标准卡面取景框 / 快照预览 -->
      <div
        class="cc-scan-stage"
        @dragover.prevent
        @drop.prevent="handleDrop"
      >
        <video
          v-show="cameraActive"
          ref="videoRef"
          playsinline
          muted
          autoplay
          class="cc-scan-video"
        ></video>

        <img
          v-if="!cameraActive && snapshotPreviewSrc"
          :src="snapshotPreviewSrc"
          :alt="t('扫描卡片快照', 'Scanned card snapshot')"
          class="cc-scan-snapshot-img"
        />

        <div v-if="!cameraActive && !snapshotPreviewSrc" class="cc-scan-placeholder" @click="triggerFileInput">
          <svg viewBox="0 0 32 24" fill="none" stroke="currentColor" stroke-width="1.6" aria-hidden="true">
            <rect x="2" y="3" width="28" height="18" rx="3" />
            <path d="M2 9h28M6 15h8" />
          </svg>
          <strong>{{ t('点击上传、拖拽或直接 Ctrl+V 粘贴卡片照片', 'Click, drop, or paste (Ctrl+V) a card photo') }}</strong>
          <span>{{ t('也可开启上方摄像头对准实体卡自动捕获正面低清快照', 'Or start camera above to align and capture your physical card') }}</span>
        </div>

        <!-- 1.586:1 卡面引导框 -->
        <div class="cc-scan-roi-frame" :class="{ 'is-locked': parsedResult.luhnValid }" aria-hidden="true">
          <span class="roi-corner tl"></span>
          <span class="roi-corner tr"></span>
          <span class="roi-corner bl"></span>
          <span class="roi-corner br"></span>
        </div>

        <div v-if="lowResImage" class="cc-snapshot-pill">
          {{ t('已自动生成低清正面图', 'Low-res front saved') }} · {{ formatByteSize(dataUrlByteSize(lowResImage.data)) }}
        </div>
      </div>

      <p v-if="cameraError" class="cc-scan-camera-tip">{{ cameraError }}</p>

      <!-- 识别结果与文本辅助修正区 -->
      <div class="cc-scan-result-panel">
        <div class="cc-result-head">
          <span class="cc-result-title">{{ t('识别结果核对（可留空直接保存为初始扫描）', 'Recognized Fields (Optional for Initial Scan)') }}</span>
          <span v-if="parsedResult.luhnValid" class="cc-luhn-tag is-ok">{{ t('卡号校验通过', 'Card Number Verified') }}</span>
          <span v-else-if="scanningBusy" class="cc-luhn-tag">{{ t('正在识别…', 'Recognizing…') }}</span>
        </div>

        <div class="cc-scan-fields-grid">
          <div class="cc-scan-field">
            <label>{{ t('银行卡号', 'Card Number') }}</label>
            <el-input
              v-model="editableFields.cardNumber"
              size="small"
              clearable
              :placeholder="t('自动识别或稍后补全', 'Auto-detected or fill later')"
            />
          </div>
          <div class="cc-scan-field">
            <label>{{ t('有效期 (MM/YY)', 'Expiry (MM/YY)') }}</label>
            <el-input
              v-model="editableFields.valid"
              size="small"
              maxlength="5"
              clearable
              placeholder="MM/YY"
            />
          </div>
          <div class="cc-scan-field">
            <label>{{ t('发卡银行', 'Issuer Bank') }}</label>
            <el-input
              v-model="editableFields.bank"
              size="small"
              clearable
              :placeholder="t('如：招商银行', 'e.g. Chase / HSBC')"
            />
          </div>
          <div class="cc-scan-field">
            <label>{{ t('国家/地区', 'Country / Region') }}</label>
            <el-input
              v-model="editableFields.country"
              size="small"
              clearable
              :placeholder="t('如：中国', 'e.g. US / HK')"
            />
          </div>
        </div>

        <!-- 粘贴手机实况文本 / OCR 文字快速解析 -->
        <div class="cc-ocr-text-assist">
          <el-input
            v-model="manualOcrText"
            type="textarea"
            :rows="2"
            :placeholder="t('可选：在此粘贴手机“实况文本”或复制的卡面文字，自动纠错提取卡号、有效期与发卡行', 'Optional: Paste copied card text / Live Text here to auto-extract number, expiry & bank')"
            @input="handleManualTextParse"
          />
        </div>

        <!-- 重复卡号温和提醒（不强制阻断双币卡/附属卡） -->
        <el-alert
          v-if="duplicateCards.length > 0"
          :title="duplicateAlertText"
          type="warning"
          :closable="false"
          show-icon
        />
      </div>
    </div>

    <template #footer>
      <div class="cc-scan-footer">
        <el-button @click="dialogVisible = false">{{ t('取消', 'Cancel') }}</el-button>
        <div class="cc-scan-footer-right">
          <el-button
            v-if="!embeddedInEditor"
            type="warning"
            plain
            :disabled="!canQuickSaveInitialScan"
            @click="handleQuickSaveInitialScan"
          >
            {{ t('直接保存（初始扫描）', 'Quick Save (Initial Scan)') }}
          </el-button>
          <el-button type="primary" :disabled="!canContinueToEditor" @click="handleContinueToEditor">
            {{ embeddedInEditor ? t('填入当前表单', 'Apply to Form') : t('进入编辑器完善', 'Continue in Editor') }}
          </el-button>
        </div>
      </div>
    </template>
  </el-dialog>
</template>

<script setup>
import { computed, inject, onUnmounted, ref, watch } from 'vue'
import { ElMessage } from 'element-plus'
import { useLocale } from '@/composables/useLocale'
import { useAutoLock } from '@/composables/useAutoLock'
import { importLowResScanImage } from '@/utils/cardImageImport'
import { dataUrlByteSize, formatByteSize, resolveCardImageSrc } from '@/utils/cardImageDisplay'
import { findDuplicateCardsByNumber } from '@/utils/cardReminderRules'
import {
  detectCardFromImageSource,
  formatScannedCardNumber,
  mergeMultiFrameScanResults,
  parseCardScanText
} from '@/utils/cardScanParser'

const props = defineProps({
  visible: { type: Boolean, default: false },
  existingCards: { type: Array, default: () => [] },
  excludeCardId: { type: String, default: '' },
  embeddedInEditor: { type: Boolean, default: false }
})

const emit = defineEmits(['update:visible', 'quick-save-initial', 'apply-to-editor'])

const { t } = inject('locale', null) || useLocale()
const providedAutoLock = inject('autoLock', null)
const { isLocked } = providedAutoLock || useAutoLock()

const dialogVisible = computed({
  get: () => props.visible,
  set: (val) => emit('update:visible', val)
})

const videoRef = ref(null)
const fileInputRef = ref(null)
const cameraActive = ref(false)
const cameraError = ref('')
const scanningBusy = ref(false)
const lowResImage = ref(null)
const manualOcrText = ref('')
const parsedResult = ref(parseCardScanText([]))
const editableFields = ref({
  cardNumber: '',
  valid: '',
  bank: '',
  country: '',
  type: '',
  cardCategory: 'credit',
  level: ''
})

let mediaStream = null
let frameTimer = null
let liveFrames = []

const snapshotPreviewSrc = computed(() => (lowResImage.value ? resolveCardImageSrc(lowResImage.value) : ''))

const applyParsedFields = (parsed, { overwriteExisting = false } = {}) => {
  if (!parsed) return
  parsedResult.value = parsed
  if (parsed.cardNumber && (overwriteExisting || !editableFields.value.cardNumber)) {
    editableFields.value.cardNumber = parsed.cardNumber
  }
  if (parsed.valid && (overwriteExisting || !editableFields.value.valid)) {
    editableFields.value.valid = parsed.valid
  }
  if (parsed.bank && (overwriteExisting || !editableFields.value.bank)) {
    editableFields.value.bank = parsed.bank
  }
  if (parsed.country && (overwriteExisting || !editableFields.value.country)) {
    editableFields.value.country = parsed.country
  }
  if (parsed.type && (overwriteExisting || !editableFields.value.type)) {
    editableFields.value.type = parsed.type
  }
  if (parsed.level && (overwriteExisting || !editableFields.value.level)) {
    editableFields.value.level = parsed.level
  }
  if (parsed.cardCategory) {
    editableFields.value.cardCategory = parsed.cardCategory
  }
}

const stopCamera = () => {
  if (frameTimer) {
    clearInterval(frameTimer)
    frameTimer = null
  }
  if (mediaStream) {
    mediaStream.getTracks().forEach(track => track.stop())
    mediaStream = null
  }
  if (videoRef.value) {
    videoRef.value.srcObject = null
  }
  cameraActive.value = false
  liveFrames = []
}

const resetScanState = () => {
  stopCamera()
  cameraError.value = ''
  scanningBusy.value = false
  lowResImage.value = null
  manualOcrText.value = ''
  parsedResult.value = parseCardScanText([])
  editableFields.value = {
    cardNumber: '',
    valid: '',
    bank: '',
    country: '',
    type: '',
    cardCategory: 'credit',
    level: ''
  }
}

watch(dialogVisible, (open) => {
  if (!open) resetScanState()
})

watch(isLocked, (locked) => {
  if (locked && dialogVisible.value) {
    dialogVisible.value = false
  }
})

onUnmounted(stopCamera)

const startLiveRecognitionLoop = () => {
  if (frameTimer) clearInterval(frameTimer)
  liveFrames = []
  frameTimer = window.setInterval(async () => {
    const video = videoRef.value
    if (!cameraActive.value || !video || video.readyState < 2 || scanningBusy.value) return
    scanningBusy.value = true
    try {
      const { supported, parsed } = await detectCardFromImageSource(video)
      if (!supported) return
      if (parsed.rawDigits || parsed.valid || parsed.bank) {
        liveFrames.push(parsed)
        if (liveFrames.length > 6) liveFrames.shift()
        const merged = mergeMultiFrameScanResults(liveFrames)
        if (merged) {
          applyParsedFields(merged, { overwriteExisting: true })
          if (merged.consensusReached) {
            await captureFromVideo()
          }
        }
      }
    } finally {
      scanningBusy.value = false
    }
  }, 550)
}

const toggleCamera = async () => {
  if (cameraActive.value) {
    stopCamera()
    return
  }
  cameraError.value = ''
  if (!navigator.mediaDevices?.getUserMedia) {
    cameraError.value = t('当前环境暂无法直接调用摄像头，请点击“选择或拍摄卡面照片”上传图片。', 'Camera API unavailable here. Please choose or take a card photo instead.')
    return
  }
  try {
    mediaStream = await navigator.mediaDevices.getUserMedia({
      video: {
        facingMode: { ideal: 'environment' },
        width: { ideal: 1280 },
        height: { ideal: 720 }
      },
      audio: false
    })
    cameraActive.value = true
    if (videoRef.value) {
      videoRef.value.srcObject = mediaStream
      await videoRef.value.play().catch(() => {})
    }
    startLiveRecognitionLoop()
  } catch {
    stopCamera()
    cameraError.value = t('未能获取摄像头权限，您可直接选择本地卡面照片或粘贴截图。', 'Camera permission denied. You can pick or paste a card photo instead.')
  }
}

const captureFromVideo = async () => {
  const video = videoRef.value
  if (!video || !video.videoWidth) return
  scanningBusy.value = true
  try {
    const snapshot = await importLowResScanImage(video, {
      side: 'front',
      name: 'scan_front_lowres.jpg',
      cropToCardAspect: true
    })
    lowResImage.value = snapshot
    const { supported, parsed } = await detectCardFromImageSource(video)
    if (supported && (parsed.rawDigits || parsed.valid || parsed.bank)) {
      liveFrames.push(parsed)
      const merged = mergeMultiFrameScanResults(liveFrames)
      applyParsedFields(merged || parsed, { overwriteExisting: true })
    }
    stopCamera()
  } catch (error) {
    ElMessage.error(error?.message || t('捕获画面失败', 'Failed to capture frame'))
  } finally {
    scanningBusy.value = false
  }
}

const processImageFile = async (file) => {
  if (!file) return
  stopCamera()
  scanningBusy.value = true
  try {
    const snapshot = await importLowResScanImage(file, {
      side: 'front',
      name: file.name || 'scan_front_lowres.jpg',
      cropToCardAspect: false
    })
    lowResImage.value = snapshot
    if (typeof createImageBitmap === 'function') {
      const bitmap = await createImageBitmap(file)
      try {
        const { supported, parsed } = await detectCardFromImageSource(bitmap)
        if (supported) {
          applyParsedFields(parsed, { overwriteExisting: true })
        }
      } finally {
        bitmap.close()
      }
    }
  } catch (error) {
    ElMessage.error(error?.message || t('读取扫描图片失败', 'Failed to process scanned image'))
  } finally {
    scanningBusy.value = false
  }
}

const triggerFileInput = () => {
  fileInputRef.value?.click()
}

const handleFilePicked = async (event) => {
  const file = event.target?.files?.[0]
  if (file) await processImageFile(file)
  if (event.target) event.target.value = ''
}

const handleDrop = async (event) => {
  const file = Array.from(event.dataTransfer?.files || []).find(f => f.type.startsWith('image/'))
  if (file) await processImageFile(file)
}

const handlePaste = async (event) => {
  const items = Array.from(event.clipboardData?.items || [])
  const imageItem = items.find(item => item.type.startsWith('image/'))
  if (imageItem) {
    event.preventDefault()
    const file = imageItem.getAsFile()
    if (file) await processImageFile(file)
  }
}

const handleManualTextParse = (value) => {
  const parsed = parseCardScanText(value)
  applyParsedFields(parsed, { overwriteExisting: true })
}

const duplicateCards = computed(() =>
  findDuplicateCardsByNumber(props.existingCards, editableFields.value.cardNumber, props.excludeCardId || null)
)

const duplicateAlertText = computed(() => {
  if (duplicateCards.value.length === 0) return ''
  const names = duplicateCards.value
    .map(c => `${c.bank || t('未设银行', 'Unknown Bank')} · ${c.alias || t('未命名卡片', 'Unnamed')}`)
    .join('、')
  return t(
    `检测到已存在相同卡号卡片（${names}）。如为同号双币卡或仍需新建可继续保存。`,
    `A card with this number already exists (${names}). You may still save if intentional.`
  )
})

const hasAnyCapturedData = computed(() => Boolean(
  lowResImage.value ||
  String(editableFields.value.cardNumber || '').trim() ||
  String(editableFields.value.bank || '').trim() ||
  String(editableFields.value.valid || '').trim() ||
  String(editableFields.value.country || '').trim()
))

const canQuickSaveInitialScan = computed(() => hasAnyCapturedData.value && !scanningBusy.value)
const canContinueToEditor = computed(() => hasAnyCapturedData.value && !scanningBusy.value)

const buildRecognizedPayload = () => {
  const formattedNo = formatScannedCardNumber(editableFields.value.cardNumber) || String(editableFields.value.cardNumber || '').trim()
  return {
    cardCategory: editableFields.value.cardCategory === 'debit' ? 'debit' : 'credit',
    country: String(editableFields.value.country || '').trim(),
    bank: String(editableFields.value.bank || '').trim(),
    cardNumber: formattedNo,
    valid: String(editableFields.value.valid || '').trim(),
    type: String(editableFields.value.type || '').trim().toUpperCase(),
    level: String(editableFields.value.level || '').trim(),
    lowResImage: lowResImage.value
  }
}

const handleQuickSaveInitialScan = () => {
  if (!canQuickSaveInitialScan.value) return
  emit('quick-save-initial', buildRecognizedPayload())
  dialogVisible.value = false
}

const handleContinueToEditor = () => {
  if (!canContinueToEditor.value) return
  emit('apply-to-editor', buildRecognizedPayload())
  dialogVisible.value = false
}
</script>

<style lang="scss">
.cc-scan-dialog.el-dialog {
  --sc-bg: #eef2fa;
  --sc-panel: #ffffff;
  --sc-input: rgba(238, 242, 250, 0.72);
  --sc-text: #1c2434;
  --sc-muted: #64748b;
  --sc-line: rgba(52, 101, 205, 0.15);
  --sc-accent: #3465cd;
  --sc-accent-soft: rgba(52, 101, 205, 0.11);

  padding: 0;
  border-radius: 16px;
  overflow: hidden;
  background: var(--sc-bg);
  border: 1px solid var(--sc-line);

  .el-dialog__header,
  .el-dialog__body,
  .el-dialog__footer {
    padding: 0;
    margin: 0;
  }

  .cc-scan-header {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    padding: 15px 20px;
    background: var(--sc-panel);
    border-bottom: 1px solid var(--sc-line);
  }

  .cc-scan-header-left {
    display: flex;
    align-items: center;
    gap: 12px;
  }

  .cc-scan-icon {
    width: 36px;
    height: 36px;
    border-radius: 10px;
    display: inline-flex;
    align-items: center;
    justify-content: center;
    color: var(--sc-accent);
    background: var(--sc-accent-soft);

    svg {
      width: 20px;
      height: 20px;
    }
  }

  .cc-scan-title {
    margin: 0;
    font-size: 16.5px;
    font-weight: 600;
    color: var(--sc-text);
  }

  .cc-scan-sub {
    margin: 2px 0 0;
    font-size: 12px;
    color: var(--sc-muted);
  }

  .cc-scan-close {
    border: none;
    background: transparent;
    color: var(--sc-muted);
    font-size: 16px;
    width: 30px;
    height: 30px;
    border-radius: 8px;
    cursor: pointer;

    &:hover {
      background: var(--sc-accent-soft);
      color: var(--sc-text);
    }
  }

  .cc-scan-body {
    padding: 16px 20px;
    display: flex;
    flex-direction: column;
    gap: 14px;
    max-height: 72vh;
    overflow-y: auto;
  }

  .cc-scan-source-bar {
    display: flex;
    flex-wrap: wrap;
    gap: 8px;
    align-items: center;
  }

  .cc-hidden-file {
    display: none;
  }

  .cc-scan-stage {
    position: relative;
    width: 100%;
    max-width: 460px;
    margin: 0 auto;
    aspect-ratio: 1.586;
    border-radius: 16px;
    overflow: hidden;
    background: linear-gradient(145deg, #0f172a, #1e293b);
    border: 1.5px solid var(--sc-line);
    display: flex;
    align-items: center;
    justify-content: center;
  }

  .cc-scan-video,
  .cc-scan-snapshot-img {
    width: 100%;
    height: 100%;
    object-fit: cover;
    display: block;
  }

  .cc-scan-placeholder {
    padding: 20px;
    text-align: center;
    color: #cbd5e1;
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 8px;
    cursor: pointer;
    z-index: 2;

    svg {
      width: 42px;
      height: 32px;
      color: #7dd3fc;
    }

    strong {
      font-size: 13.5px;
      color: #f8fafc;
    }

    span {
      font-size: 11.5px;
      color: #94a3b8;
    }
  }

  .cc-scan-roi-frame {
    position: absolute;
    inset: 7%;
    border-radius: 12px;
    border: 1px dashed rgba(255, 255, 255, 0.35);
    pointer-events: none;
    transition: border-color 0.2s ease;

    &.is-locked {
      border-color: #34d399;
      box-shadow: 0 0 0 2px rgba(52, 211, 153, 0.24);
    }

    .roi-corner {
      position: absolute;
      width: 18px;
      height: 18px;
      border-color: #38bdf8;
      border-style: solid;
      border-width: 0;
    }
    .roi-corner.tl { top: -1px; left: -1px; border-top-width: 2.5px; border-left-width: 2.5px; border-top-left-radius: 8px; }
    .roi-corner.tr { top: -1px; right: -1px; border-top-width: 2.5px; border-right-width: 2.5px; border-top-right-radius: 8px; }
    .roi-corner.bl { bottom: -1px; left: -1px; border-bottom-width: 2.5px; border-left-width: 2.5px; border-bottom-left-radius: 8px; }
    .roi-corner.br { bottom: -1px; right: -1px; border-bottom-width: 2.5px; border-right-width: 2.5px; border-bottom-right-radius: 8px; }
  }

  .cc-snapshot-pill {
    position: absolute;
    left: 10px;
    bottom: 10px;
    padding: 3px 10px;
    border-radius: 999px;
    font-size: 11px;
    font-weight: 600;
    color: #ecfdf5;
    background: rgba(6, 95, 70, 0.85);
    border: 1px solid rgba(52, 211, 153, 0.45);
    z-index: 3;
  }

  .cc-scan-camera-tip {
    margin: 0;
    font-size: 12px;
    color: #b45309;
  }

  .cc-scan-result-panel {
    padding: 14px 16px;
    border-radius: 12px;
    background: var(--sc-panel);
    border: 1px solid var(--sc-line);
    display: flex;
    flex-direction: column;
    gap: 12px;
  }

  .cc-result-head {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 8px;
    flex-wrap: wrap;
  }

  .cc-result-title {
    font-size: 12.5px;
    font-weight: 600;
    color: var(--sc-text);
  }

  .cc-luhn-tag {
    font-size: 11px;
    font-weight: 600;
    padding: 2px 8px;
    border-radius: 999px;
    background: var(--sc-accent-soft);
    color: var(--sc-accent);

    &.is-ok {
      background: rgba(16, 185, 129, 0.14);
      color: #059669;
    }
  }

  .cc-scan-fields-grid {
    display: grid;
    grid-template-columns: repeat(2, minmax(0, 1fr));
    gap: 10px 12px;

    @media (max-width: 560px) {
      grid-template-columns: 1fr;
    }
  }

  .cc-scan-field {
    display: flex;
    flex-direction: column;
    gap: 4px;

    label {
      font-size: 11.5px;
      color: var(--sc-muted);
      font-weight: 500;
    }
  }

  .cc-scan-footer {
    display: flex;
    align-items: center;
    justify-content: space-between;
    flex-wrap: wrap;
    gap: 10px;
    padding: 12px 20px;
    background: var(--sc-panel);
    border-top: 1px solid var(--sc-line);
  }

  .cc-scan-footer-right {
    display: flex;
    flex-wrap: wrap;
    gap: 8px;
  }
}

html.dark .cc-scan-dialog.el-dialog {
  --sc-bg: #0f172a;
  --sc-panel: rgba(30, 41, 59, 0.8);
  --sc-input: rgba(15, 23, 42, 0.65);
  --sc-text: #f1f5f9;
  --sc-muted: #94a3b8;
  --sc-line: rgba(148, 163, 184, 0.2);
  --sc-accent: #38bdf8;
  --sc-accent-soft: rgba(56, 189, 248, 0.16);

  .cc-scan-camera-tip {
    color: #fbbf24;
  }

  .cc-luhn-tag.is-ok {
    color: #34d399;
  }
}
</style>
