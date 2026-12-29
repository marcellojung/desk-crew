'use strict'
// 선반의 자리 (창 왼쪽 위가 원점). 크기는 맥 앱의 ShelfLayout과 같습니다.
const slot = 122, side = 18, gear = 40, margin = 24, bottom = 14, height = 262, foldedSlot = 36

const windowSize = count => ({ width: margin * 2 + side * 2 + slot * count + gear, height })
const shelfRect = count => ({ x: margin, y: height - bottom - 74, width: windowSize(count).width - margin * 2, height: 74 })

/** 접은 선반. 펼친 선반의 아래 가운데에 놓입니다. */
function foldedRect(count) {
  const shelf = shelfRect(count), width = foldedSlot * count + 24
  return { x: shelf.x + (shelf.width - width) / 2, y: height - bottom - 44, width, height: 44 }
}

/** 마우스를 받는 캐릭터 자리 */
function personRect(index, isHovered) {
  const width = isHovered ? 118 : 92, tall = isHovered ? 164 : 116, center = margin + side + slot * (index + 0.5)
  return { x: center - width / 2, y: height - 20 - tall, width, height: tall }
}

const contains = (rect, point) => point.x >= rect.x && point.x < rect.x + rect.width && point.y >= rect.y && point.y < rect.y + rect.height

/** 마우스가 무엇 위에 있는지 */
function hitTest(point, { count, isFolded, hovered }) {
  if (isFolded) return { isInside: contains(foldedRect(count), point), hovered: null }
  const found = Array.from({ length: count }, (_, index) => index).find(index => contains(personRect(index, hovered === index), point))
  return { isInside: found !== undefined || contains(shelfRect(count), point), hovered: found ?? null }
}

/** 화면 밖으로 나간 만큼만 안으로 옮긴 창의 자리. 보이는 부분(접은 선반이나 펼친 선반)을 기준으로 합니다. */
function settle(home, area, { count, isFolded }) {
  const rect = isFolded ? foldedRect(count) : shelfRect(count)
  const inside = (start, size, areaStart, areaSize) => Math.max(areaStart, Math.min(start, areaStart + areaSize - size))
  return {
    x: Math.round(inside(home.x + rect.x, rect.width, area.x, area.width) - rect.x),
    y: Math.round(inside(home.y + rect.y, rect.height, area.y, area.height) - rect.y),
  }
}

module.exports = { windowSize, shelfRect, foldedRect, personRect, hitTest, settle }
