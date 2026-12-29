import { describe, expect, it } from 'vitest'
import {
  disambiguateOcrDigits,
  extractCardNumberCandidates,
  extractExpiryDate,
  isValidLuhn,
  mergeMultiFrameScanResults,
  orderOcrObservations,
  parseCardScanText
} from './cardScanParser'
import { assignCardImageSide, findCardImageBySide, normalizeCardImages } from './cardImageDisplay'
import { activeCards, activeRecord, cardsEqualForSync, mergeRecords } from './syncProtocol'
import { migrateCardData, needsMigration } from './cardDataMigration'

describe('cardScanParser accuracy upgrades', () => {
  it('validates Luhn and disambiguates embossed OCR digits without mutating bank text', () => {
    expect(isValidLuhn('4111111111111111')).toBe(true)
    expect(isValidLuhn('4111111111111112')).toBe(false)
    expect(disambiguateOcrDigits('4111O0O0Il111111')).toEqual({
      digits: '4111000011111111',
      substitutions: 4
    })

    const candidates = extractCardNumberCandidates(['VALID THRU', '4111 1111 1111 111l'])
    expect(candidates[0].digits).toBe('4111111111111111')
    expect(candidates[0].luhn).toBe(true)
  })

  it('prefers VALID THRU over VALID FROM and picks later date when both appear', () => {
    expect(extractExpiryDate(['VALID FROM 06/23   VALID THRU 08/29'])).toBe('08/29')
    expect(extractExpiryDate(['04/24', '09/30'])).toBe('09/30')
    // Embossed slash misread as 1 near VALID THRU
    expect(extractExpiryDate(['VALID THRU 08129'])).toBe('08/29')
  })

  it('orders multi-box observations spatially and detects bank, country, network and Amex 15-digit formatting', () => {
    const observations = [
      { rawValue: '0005', boundingBox: { x: 220, y: 110, width: 60, height: 18 } },
      { rawValue: '3782', boundingBox: { x: 20, y: 112, width: 60, height: 18 } },
      { rawValue: '8224631', boundingBox: { x: 100, y: 111, width: 95, height: 18 } },
      { rawValue: '招商银行 PLATINUM', boundingBox: { x: 20, y: 24, width: 180, height: 22 } },
      { rawValue: 'GOOD THRU 11/31', boundingBox: { x: 140, y: 160, width: 120, height: 16 } }
    ]
    const ordered = orderOcrObservations(observations)
    expect(ordered[0]).toBe('招商银行 PLATINUM')
    expect(ordered[1]).toBe('3782 8224631 0005')

    const parsed = parseCardScanText(observations)
    expect(parsed.rawDigits).toBe('378282246310005')
    expect(parsed.cardNumber).toBe('3782 822463 10005')
    expect(parsed.luhnValid).toBe(true)
    expect(parsed.valid).toBe('11/31')
    expect(parsed.bank).toBe('招商银行')
    expect(parsed.country).toBe('中国')
    expect(parsed.network).toBe('amex')
  })

  it('reaches multi-frame consensus across live scan frames', () => {
    const f1 = parseCardScanText(['Chase', '4111 1111 1111 1111'])
    const f2 = parseCardScanText(['Chase', '4111 1111 1111 1111', 'VALID THRU 10/29'])
    const consensus = mergeMultiFrameScanResults([f1, f2])
    expect(consensus.consensusReached).toBe(true)
    expect(consensus.rawDigits).toBe('4111111111111111')
    expect(consensus.valid).toBe('10/29')
    expect(consensus.bank).toBe('摩根大通银行')
    expect(consensus.country).toBe('美国')
    expect(consensus.type).toBe('USD')
  })
})

describe('SyncV4 v1.1 omit-at-default & front/back image side invariants', () => {
  it('omits null sortOrder, null createdAt, false isInitialScan, and unassigned image side from SyncV4 JSON', () => {
    const base = {
      id: 'v11-card',
      country: 'CN',
      bank: '中国银行',
      cardNumber: '6225888888881234',
      lastModifyTime: 1760000001000
    }
    const withDefaults = {
      ...base,
      sortOrder: null,
      createdAt: null,
      isInitialScan: false,
      cardImages: [{ id: 'img-a', data: 'data:image/jpeg;base64,/9j/2Q==', side: '' }]
    }
    expect(cardsEqualForSync(
      { ...base, cardImages: [{ id: 'img-a', data: 'data:image/jpeg;base64,/9j/2Q==' }] },
      withDefaults
    )).toBe(true)

    const rec = activeRecord(withDefaults, '2026-06-01T00:00:00.000Z')
    expect(rec.card).not.toHaveProperty('sortOrder')
    expect(rec.card).not.toHaveProperty('createdAt')
    expect(rec.card).not.toHaveProperty('isInitialScan')
    expect(rec.card.cardImages[0]).not.toHaveProperty('side')

    const populated = activeRecord({
      ...base,
      sortOrder: 0,
      createdAt: 1760000000500,
      isInitialScan: true,
      cardImages: [
        { id: 'img-1', data: 'data:image/jpeg;base64,/9j/2Q==', side: 'front' },
        { id: 'img-2', data: 'data:image/jpeg;base64,/9j/2Q==', side: 'back' }
      ]
    }, '2026-06-02T00:00:00.000Z')
    const mergedCard = activeCards(mergeRecords([rec], [populated]))[0]
    expect(mergedCard.sortOrder).toBe(0)
    expect(mergedCard.createdAt).toBe(1760000000500)
    expect(mergedCard.isInitialScan).toBe(true)
    expect(mergedCard.cardImages[0].side).toBe('front')
    expect(mergedCard.cardImages[1].side).toBe('back')
  })

  it('never backfills createdAt on legacy card migration and keeps at most one front and one back image', () => {
    const migrated = migrateCardData({
      id: 'legacy-no-created',
      cardCategory: 'credit',
      country: 'CN',
      bank: '工商银行',
      cardNumber: '6222020000001234',
      valid: '08/30',
      isSharedLimit: true,
      billingDaySpendingToNextBill: true,
      lastModifyTime: 1760000001000
    })
    expect(migrated.createdAt).toBeUndefined()
    expect(migrated.sortOrder).toBeUndefined()
    expect(migrated.isInitialScan).toBeUndefined()
    expect(needsMigration(migrated)).toBe(false)

    const imgs = normalizeCardImages([
      { id: '1', data: 'data:image/jpeg;base64,/9j/2Q==', side: 'front' },
      { id: '2', data: 'data:image/jpeg;base64,/9j/2Q==', side: 'front' }
    ])
    expect(imgs[0].side).toBe('front')
    expect(imgs[1].side).toBeUndefined()

    const reassigned = assignCardImageSide(imgs, '2', 'front')
    expect(reassigned[0].side).toBeUndefined()
    expect(reassigned[1].side).toBe('front')
    expect(findCardImageBySide(reassigned, 'front')?.image.id).toBe('2')
  })
})
