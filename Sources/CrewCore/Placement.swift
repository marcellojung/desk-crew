import CoreGraphics

extension CGRect {
    /// 이 사각형을 `area` 안으로 들이려면 옮겨야 하는 만큼. 이미 안에 있으면 0입니다.
    public func shift(into area: CGRect) -> CGVector {
        CGVector(
            dx: max(area.minX - minX, min(0, area.maxX - maxX)),
            dy: max(area.minY - minY, min(0, area.maxY - maxY)))
    }
}
