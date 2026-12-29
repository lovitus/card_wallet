<template>
  <el-dialog
    v-model="dialogVisible"
    :show-close="false"
    width="560px"
    top="6vh"
    append-to-body
    :close-on-click-modal="false"
    class="cc-crop-dialog mobile-dialog"
  >
    <template #header="{ close }">
      <div class="cc-crop-header">
        <div>
          <h3 class="cc-crop-title">{{ t('裁剪并设为卡面', 'Crop Card Face') }}</h3>
          <p class="cc-crop-sub">{{ t('拖拽移动、滚轮或滑块缩放，对齐标准卡面比例 (1.586:1)', 'Drag to pan and zoom to fit standard card ratio (1.586:1)') }}</p>
        </div>
        <button type="button" class="cc-crop-close" :aria-label="t('关闭', 'Close')" @click="close">✕</button>
      </div>
    </template>

    <div class="cc-crop-body">
      <!-- 正反面归属切换 -->
      <div class="cc-crop-side-bar" role="radiogroup" :aria-label="t('卡面位置', 'Card face side')">
        <button
          type="button"
          class="cc-side-pill"
          :class="{ active: targetSide === 'front' }"
          @click="targetSide = 'front'"
        >
          {{ t('设为正面 (Front)', 'Set as Front') }}
        </button>
        <button
          type="button"
          class="cc-side-pill"
          :class="{ active: targetSide === 'back' }"
          @click="targetSide = 'back'"
        >
          {{ t('设为背面 (Back)', 'Set as Back') }}
        </button>
      </div>

      <!-- 1.586:1 交互裁剪视口：仅在此手柄区域禁用默认触摸滚动 -->
      <div
        ref="viewportRef"
        class="cc-crop-viewport"
        :class="{ 'is-dragging': isDragging }"
        @pointerdown="onPointerDown"
        @pointermove="onPointerMove"
        @pointerup="onPointerUp"
        @pointercancel="onPointerUp"
        @lostpointercapture="onPointerUp"
        @wheel.prevent="onWheel"
      >
        <img
          v-if="imageSrc"
          ref="imgRef"
          :src="imageSrc"
          :alt="t('待裁剪卡片图片', 'Card image to crop')"
          class="cc-crop-img"
          :style="imageTransformStyle"
          draggable="false"
          @load="onImageLoad"
        />
        <!-- 实体卡圆角参考辅助线 -->
        <div class="cc-crop-guide" aria-hidden="true">
          <span v-if="targetSide === 'front'" class="cc-guide-chip"></span>
          <span v-else class="cc-guide-magstripe"></span>
          <span class="cc-guide-badge">{{ targetSide === 'front' ? t('正面预览区', 'Front Face') : t('背面预览区', 'Back Face') }}</span>
        </div>
      </div>

      <!-- 缩放与旋转控制栏 -->
      <div class="cc-crop-controls">
        <div class="cc-zoom-row">
          <span class="cc-ctrl-label">{{ t('缩放', 'Zoom') }}</span>
          <input
            v-model.number="zoom"
            type="range"
            min="1"
            max="4"
            step="0.02"
            class="cc-zoom-slider"
            :aria-label="t('缩放比例', 'Zoom scale')"
          />
          <span class="cc-zoom-val">{{ Math.round(zoom * 100) }}%</span>
        </div>
        <div class="cc-action-btns">
          <el-button size="small" @click="rotate90">
            {{ t('旋转 90°', 'Rotate 90°') }}
          </el-button>
          <el-button size="small" @click="resetTransform">
            {{ t('重置位置', 'Reset') }}
          </el-button>
        </div>
      </div>
    </div>

    <template #footer>
      <div class="cc-crop-footer">
        <el-button @click="dialogVisible = false">{{ t('取消', 'Cancel') }}</el-button>
        <el-button type="primary" :loading="saving" @click="confirmCrop">
          {{ targetSide === 'front' ? t('确认设为正面', 'Apply as Front') : t('确认设为背面', 'Apply as Back') }}
        </el-button>
      </div>
    </template>
  </el-dialog>
</template>

<script setup>
import { computed, inject, nextTick, onMounted, onUnmounted, ref, watch } from 'vue'
import { ElMessage } from 'element-plus'
import { useLocale } from '@/composables/useLocale'
import { renderCroppedCardImage, SCAN_IMAGE_LIMITS } from '@/utils/cardImageImport'

const props = defineProps({
  visible: { type: Boolean, default: false },
  imageSrc: { type: String, default: '' },
  initialSide: { type: String, default: 'front' },
  imageName: { type: String, default: '' }
})

const emit = defineEmits(['update:visible', 'cropped'])
const { t } = inject('locale', null) || useLocale()

const dialogVisible = computed({
  get: () => props.visible,
  set: (val) => emit('update:visible', val)
})

const viewportRef = ref(null)
const imgRef = ref(null)
const targetSide = ref('front')
const zoom = ref(1)
const rotation = ref(0)
const offsetX = ref(0)
const offsetY = ref(0)
const naturalW = ref(0)
const naturalH = ref(0)
const viewportW = ref(440)
const viewportH = ref(Math.round(440 / SCAN_IMAGE_LIMITS.aspectRatio))
const isDragging = ref(false)
const saving = ref(false)

let activePointerId = null
let startX = 0
let startY = 0
let startOffsetX = 0
let startOffsetY = 0
let resizeObserver = null

const measureViewport = () => {
  const el = viewportRef.value
  if (!el) return
  const rect = el.getBoundingClientRect()
  if (rect.width > 40 && rect.height > 40) {
    viewportW.value = rect.width
    viewportH.value = rect.height
  }
}

onMounted(() => {
  if (typeof ResizeObserver === 'function') {
    resizeObserver = new ResizeObserver(() => measureViewport())
    if (viewportRef.value) resizeObserver.observe(viewportRef.value)
  }
})

onUnmounted(() => {
  resizeObserver?.disconnect()
  resizeObserver = null
})

watch(viewportRef, (el) => {
  if (el && resizeObserver) {
    resizeObserver.disconnect()
    resizeObserver.observe(el)
  }
  measureViewport()
})

const resetTransform = () => {
  zoom.value = 1
  rotation.value = 0
  offsetX.value = 0
  offsetY.value = 0
  measureViewport()
}

watch(
  () => [props.visible, props.imageSrc, props.initialSide],
  async ([open, , side]) => {
    if (open) {
      targetSide.value = side === 'back' ? 'back' : 'front'
      resetTransform()
      await nextTick()
      measureViewport()
    }
  },
  { immediate: true }
)

const onImageLoad = (event) => {
  const img = event?.target
  if (img) {
    naturalW.value = img.naturalWidth || 1
    naturalH.value = img.naturalHeight || 1
  }
  measureViewport()
}

const baseCoverScale = computed(() => {
  const w = naturalW.value || 1
  const h = naturalH.value || 1
  const swapped = rotation.value === 90 || rotation.value === 270
  const rw = swapped ? h : w
  const rh = swapped ? w : h
  return Math.max(viewportW.value / rw, viewportH.value / rh)
})

const imageTransformStyle = computed(() => {
  const scale = baseCoverScale.value * zoom.value
  return {
    width: naturalW.value ? `${naturalW.value}px` : 'auto',
    height: naturalH.value ? `${naturalH.value}px` : 'auto',
    transform: `translate(-50%, -50%) translate(${offsetX.value}px, ${offsetY.value}px) rotate(${rotation.value}deg) scale(${scale})`
  }
})

const onPointerDown = (event) => {
  if (event.button !== undefined && event.button !== 0) return
  if (activePointerId !== null) return
  measureViewport()
  activePointerId = event.pointerId
  isDragging.value = true
  startX = event.clientX
  startY = event.clientY
  startOffsetX = offsetX.value
  startOffsetY = offsetY.value
  viewportRef.value?.setPointerCapture?.(event.pointerId)
}

const onPointerMove = (event) => {
  if (!isDragging.value || event.pointerId !== activePointerId) return
  offsetX.value = startOffsetX + (event.clientX - startX)
  offsetY.value = startOffsetY + (event.clientY - startY)
}

const onPointerUp = (event) => {
  if (activePointerId !== null && event?.pointerId !== undefined && event.pointerId !== activePointerId) return
  isDragging.value = false
  activePointerId = null
}

const onWheel = (event) => {
  const delta = event.deltaY < 0 ? 0.12 : -0.12
  zoom.value = Math.min(4, Math.max(1, Number((zoom.value + delta).toFixed(2))))
}

const rotate90 = () => {
  rotation.value = (rotation.value + 90) % 360
}

const confirmCrop = async () => {
  if (!props.imageSrc || saving.value) return
  measureViewport()
  saving.value = true
  try {
    const cropped = await renderCroppedCardImage(
      imgRef.value || props.imageSrc,
      {
        zoom: zoom.value,
        offsetX: offsetX.value,
        offsetY: offsetY.value,
        rotation: rotation.value,
        viewportWidth: viewportW.value,
        viewportHeight: viewportH.value
      },
      targetSide.value,
      props.imageName
    )
    emit('cropped', { image: cropped, side: targetSide.value })
    dialogVisible.value = false
  } catch (error) {
    ElMessage.error(error?.message || t('图片裁剪失败', 'Failed to crop image'))
  } finally {
    saving.value = false
  }
}
</script>

<style lang="scss">
.cc-crop-dialog.el-dialog {
  --crop-bg: #eef2fa;
  --crop-panel: #ffffff;
  --crop-text: #1c2434;
  --crop-muted: #64748b;
  --crop-line: rgba(52, 101, 205, 0.16);
  --crop-accent: #3465cd;
  --crop-accent-soft: rgba(52, 101, 205, 0.12);

  padding: 0;
  border-radius: 16px;
  overflow: hidden;
  background: var(--crop-bg);
  border: 1px solid var(--crop-line);

  .el-dialog__header,
  .el-dialog__body,
  .el-dialog__footer {
    padding: 0;
    margin: 0;
  }

  .cc-crop-header {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    padding: 15px 20px;
    background: var(--crop-panel);
    border-bottom: 1px solid var(--crop-line);
  }

  .cc-crop-title {
    margin: 0;
    font-size: 16px;
    font-weight: 600;
    color: var(--crop-text);
  }

  .cc-crop-sub {
    margin: 3px 0 0;
    font-size: 12px;
    color: var(--crop-muted);
  }

  .cc-crop-close {
    border: none;
    background: transparent;
    color: var(--crop-muted);
    font-size: 16px;
    width: 30px;
    height: 30px;
    border-radius: 8px;
    cursor: pointer;

    &:hover {
      background: var(--crop-accent-soft);
      color: var(--crop-text);
    }
  }

  .cc-crop-body {
    padding: 18px 20px;
    display: flex;
    flex-direction: column;
    gap: 14px;
  }

  .cc-crop-side-bar {
    display: grid;
    grid-template-columns: 1fr 1fr;
    gap: 8px;
    padding: 4px;
    border-radius: 10px;
    background: var(--crop-panel);
    border: 1px solid var(--crop-line);
  }

  .cc-side-pill {
    border: 1px solid transparent;
    border-radius: 7px;
    padding: 7px 12px;
    font-size: 12.5px;
    font-weight: 600;
    background: transparent;
    color: var(--crop-muted);
    cursor: pointer;
    transition: all 0.16s ease;

    &.active {
      background: var(--crop-accent);
      color: #ffffff;
    }
  }

  .cc-crop-viewport {
    position: relative;
    width: 100%;
    aspect-ratio: 1.586;
    border-radius: 16px;
    overflow: hidden;
    background: #0b1120;
    border: 1.5px solid var(--crop-line);
    cursor: grab;
    touch-action: none;
    -webkit-user-select: none;
    user-select: none;
    box-shadow: 0 12px 28px rgba(15, 23, 42, 0.22);

    &.is-dragging {
      cursor: grabbing;
    }
  }

  .cc-crop-img {
    position: absolute;
    top: 50%;
    left: 50%;
    max-width: none;
    max-height: none;
    transform-origin: center center;
    pointer-events: none;
  }

  .cc-crop-guide {
    position: absolute;
    inset: 0;
    border-radius: 16px;
    box-shadow: inset 0 0 0 1.5px rgba(255, 255, 255, 0.38);
    pointer-events: none;

    .cc-guide-chip {
      position: absolute;
      left: 8%;
      top: 38%;
      width: 12%;
      height: 15%;
      border-radius: 5px;
      border: 1px dashed rgba(255, 255, 255, 0.55);
      background: rgba(255, 255, 255, 0.08);
    }

    .cc-guide-magstripe {
      position: absolute;
      left: 0;
      right: 0;
      top: 14%;
      height: 16%;
      border-top: 1px dashed rgba(255, 255, 255, 0.45);
      border-bottom: 1px dashed rgba(255, 255, 255, 0.45);
      background: rgba(0, 0, 0, 0.2);
    }

    .cc-guide-badge {
      position: absolute;
      right: 10px;
      bottom: 10px;
      padding: 2px 8px;
      border-radius: 999px;
      font-size: 11px;
      font-weight: 600;
      color: #f8fafc;
      background: rgba(15, 23, 42, 0.65);
      border: 1px solid rgba(255, 255, 255, 0.22);
    }
  }

  .cc-crop-controls {
    display: flex;
    align-items: center;
    justify-content: space-between;
    flex-wrap: wrap;
    gap: 12px;
    padding: 10px 14px;
    border-radius: 11px;
    background: var(--crop-panel);
    border: 1px solid var(--crop-line);
  }

  .cc-zoom-row {
    display: flex;
    align-items: center;
    gap: 10px;
    flex: 1 1 220px;
  }

  .cc-ctrl-label {
    font-size: 12px;
    color: var(--crop-muted);
    white-space: nowrap;
  }

  .cc-zoom-slider {
    flex: 1;
    accent-color: var(--crop-accent);
  }

  .cc-zoom-val {
    font-size: 12px;
    font-variant-numeric: tabular-nums;
    color: var(--crop-text);
    width: 42px;
    text-align: right;
  }

  .cc-action-btns {
    display: flex;
    gap: 8px;
  }

  .cc-crop-footer {
    display: flex;
    justify-content: flex-end;
    gap: 8px;
    padding: 12px 20px;
    background: var(--crop-panel);
    border-top: 1px solid var(--crop-line);
  }
}

html.dark .cc-crop-dialog.el-dialog {
  --crop-bg: #0f172a;
  --crop-panel: rgba(30, 41, 59, 0.85);
  --crop-text: #f1f5f9;
  --crop-muted: #94a3b8;
  --crop-line: rgba(148, 163, 184, 0.2);
  --crop-accent: #38bdf8;
  --crop-accent-soft: rgba(56, 189, 248, 0.16);

  .cc-side-pill.active {
    color: #0b1120;
  }
}
</style>
