import AppKit
import Metal
import SceneKit

// 직원 그림을 3D 점토 인형으로 굽습니다: swift run render-characters <폴더>
// 같은 이름의 PNG로 바꾸면 다른 그림을 쓸 수 있습니다.

func color(_ hex: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}

func clay(_ hex: UInt32, rough: CGFloat = 0.62, metal: CGFloat = 0) -> SCNMaterial {
    let m = SCNMaterial()
    m.lightingModel = .physicallyBased
    m.diffuse.contents = color(hex)
    m.roughness.contents = rough
    m.metalness.contents = metal
    return m
}

extension SCNNode {
    @discardableResult
    func add(_ g: SCNGeometry, _ m: SCNMaterial, at p: (Double, Double, Double), scale s: (Double, Double, Double) = (1, 1, 1), turn r: (Double, Double, Double) = (0, 0, 0)) -> SCNNode {
        g.materials = [m]
        let n = SCNNode(geometry: g)
        n.position = SCNVector3(p.0, p.1, p.2)
        n.scale = SCNVector3(s.0, s.1, s.2)
        n.eulerAngles = SCNVector3(r.0, r.1, r.2)
        addChildNode(n)
        return n
    }
}

func ball(_ r: Double) -> SCNGeometry {
    let g = SCNSphere(radius: r)
    g.segmentCount = 96
    return g
}
func ring(_ r: Double, _ pipe: Double) -> SCNGeometry {
    let g = SCNTorus(ringRadius: r, pipeRadius: pipe)
    g.ringSegmentCount = 96
    g.pipeSegmentCount = 32
    return g
}
func pill(_ r: Double, _ h: Double) -> SCNGeometry {
    let g = SCNCapsule(capRadius: r, height: h)
    g.radialSegmentCount = 64
    g.capSegmentCount = 32
    return g
}
/// 끝이 둥근 귀 (원뿔 끝에 작은 공)
func ear(_ parent: SCNNode, _ m: SCNMaterial, at p: (Double, Double, Double), base: Double, height: Double, tilt: Double, depth: Double = 0.45) {
    let holder = SCNNode()
    holder.position = SCNVector3(p.0, p.1, p.2)
    holder.eulerAngles.z = tilt
    holder.scale.z = depth
    parent.addChildNode(holder)
    let cone = SCNCone(topRadius: base * 0.16, bottomRadius: base, height: height)
    cone.radialSegmentCount = 64
    holder.add(cone, m, at: (0, height / 2, 0))
    holder.add(ball(base * 0.17), m, at: (0, height, 0))
}

enum Pose: String, CaseIterable { case idle, blink, work1, work2 }

func eyes(_ head: SCNNode, x: Double, y: Double, z: Double, r: Double, closed: Bool, iris: UInt32? = nil) {
    for side in [-1.0, 1.0] {
        if closed {
            head.add(pill(r * 0.13, r * 1.7), clay(0x2B211E), at: (side * x, y, z + r * 0.62), turn: (0, side * 0.25, .pi / 2 - side * 0.2))
            continue
        }
        if let iris {
            head.add(ball(r), clay(iris, rough: 0.12), at: (side * x, y, z), scale: (1, 1, 0.6))
            head.add(ball(r * 0.66), clay(0x15110F, rough: 0.08), at: (side * x * 0.97, y, z + r * 0.36), scale: (1, 1, 0.5))
        } else {
            head.add(ball(r), clay(0x17110F, rough: 0.06), at: (side * x, y, z), scale: (0.88, 1.06, 0.6))
        }
        let shine = clay(0xFFFFFF)
        shine.emission.contents = NSColor.white
        head.add(ball(r * 0.2), shine, at: (side * x + r * 0.28, y + r * 0.36, z + r * 0.62))
        head.add(ball(r * 0.1), shine, at: (side * x - r * 0.24, y - r * 0.28, z + r * 0.62))
    }
}

func cat(_ head: SCNNode, _ body: SCNNode, closed: Bool) {
    let fur = clay(0xF0A35E), cream = clay(0xFFF0DC), pink = clay(0xF08D8F), dark = clay(0x33394A, rough: 0.35)
    head.add(ball(0.66), fur, at: (0, 0, 0), scale: (1.12, 0.95, 0.96))
    for s in [-1.0, 1.0] {
        ear(head, fur, at: (s * 0.42, 0.38, 0), base: 0.27, height: 0.42, tilt: -s * 0.3)
        ear(head, pink, at: (s * 0.42, 0.4, 0.09), base: 0.17, height: 0.29, tilt: -s * 0.3, depth: 0.3)
        head.add(ball(0.17), cream, at: (s * 0.11, -0.2, 0.55), scale: (1, 0.78, 0.7))
        head.add(ball(0.12), clay(0xF4887A), at: (s * 0.47, -0.17, 0.42), scale: (1, 0.6, 0.4), turn: (0, s * 0.7, 0))
        for k in [-1.0, 1.0] { head.add(pill(0.008, 0.34), clay(0xFFF8EE), at: (s * 0.44, -0.2 + k * 0.035, 0.6), turn: (0, -s * 0.5, .pi / 2 + s * k * 0.12)) }
        // 헤드폰
        head.add(pill(0.2, 0.46), dark, at: (s * 0.76, -0.02, 0), scale: (0.55, 1, 1))
        head.add(ball(0.15), clay(0x5CD6C0, rough: 0.3), at: (s * 0.86, -0.02, 0), scale: (0.35, 1, 1))
    }
    head.add(ring(0.74, 0.055), dark, at: (0, 0, 0), scale: (1.03, 1, 1), turn: (.pi / 2, 0, 0))
    for x in [-0.13, 0, 0.13] { head.add(pill(0.032, 0.2), clay(0xD07B38), at: (x, 0.5, 0.42), turn: (-0.75, 0, x * 0.8)) }
    head.add(ball(0.062), pink, at: (0, -0.09, 0.66), scale: (1.25, 0.8, 0.7))
    eyes(head, x: 0.27, y: 0.06, z: 0.52, r: 0.125, closed: closed)
    let hood = clay(0x2FA08E)
    body.add(ring(0.36, 0.13), hood, at: (0, 0.52, 0), scale: (1.12, 1, 1))
    for s in [-1.0, 1.0] { body.add(pill(0.022, 0.26), clay(0xF7F4EC), at: (s * 0.12, 0.28, 0.53), turn: (-0.2, 0, 0)) }
}

func owl(_ head: SCNNode, _ body: SCNNode, closed: Bool) {
    let feather = clay(0x8B6B52), pale = clay(0xF3E2C6), gold = clay(0xD9A441, rough: 0.25, metal: 0.8)
    head.add(ball(0.68), feather, at: (0, 0, 0), scale: (1.14, 0.95, 0.94))
    for s in [-1.0, 1.0] {
        ear(head, clay(0x6E523E), at: (s * 0.46, 0.38, 0.05), base: 0.19, height: 0.4, tilt: -s * 0.55)
        head.add(ball(0.36), pale, at: (s * 0.27, 0.02, 0.37), scale: (1, 1.04, 0.6), turn: (0, s * 0.25, 0))
        head.add(ring(0.235, 0.028), gold, at: (s * 0.275, 0.04, 0.72), turn: (.pi / 2, 0, -s * 0.16))
    }
    head.add(pill(0.024, 0.13), gold, at: (0, 0.07, 0.75), turn: (0, 0, .pi / 2))
    let beak = SCNCone(topRadius: 0.015, bottomRadius: 0.1, height: 0.24)
    beak.radialSegmentCount = 64
    head.add(beak, clay(0xF2A03D, rough: 0.4), at: (0, -0.17, 0.66), scale: (0.9, 1, 0.8), turn: (.pi - 0.35, 0, 0))
    eyes(head, x: 0.27, y: 0.04, z: 0.56, r: 0.16, closed: closed, iris: 0xF6B73C)
    body.add(ball(0.33), clay(0xFFFFFF), at: (0, 0.2, 0.33), scale: (0.85, 1.25, 0.72))
    for s in [-1.0, 1.0] {
        body.add(ball(0.12), clay(0xC8404B, rough: 0.45), at: (s * 0.12, 0.42, 0.57), scale: (1.05, 0.7, 0.5), turn: (0, 0, s * 0.35))
    }
    body.add(ball(0.055), clay(0xA9303B, rough: 0.45), at: (0, 0.42, 0.62))
}

func dog(_ head: SCNNode, _ body: SCNNode, closed: Bool) {
    let fur = clay(0xE0A860), ears = clay(0xB87A3C), cream = clay(0xFFF3DF), dark = clay(0x2A2422, rough: 0.2)
    head.add(ball(0.66), fur, at: (0, 0, 0), scale: (1.06, 1, 0.96))
    for s in [-1.0, 1.0] {
        head.add(ball(0.3), ears, at: (s * 0.68, -0.02, 0), scale: (0.52, 1.35, 0.78), turn: (0, 0, s * 0.2))
        head.add(ball(0.2), cream, at: (s * 0.12, -0.2, 0.55), scale: (1, 0.86, 0.85))
        head.add(ball(0.12), clay(0xF39A7C), at: (s * 0.43, -0.12, 0.47), scale: (1, 0.6, 0.4), turn: (0, s * 0.6, 0))
        head.add(ball(0.055), clay(0xB57B3C), at: (s * 0.24, 0.29, 0.56), scale: (1.5, 0.6, 0.5), turn: (0, 0, -s * 0.28))
    }
    head.add(ball(0.12), clay(0xF07F86, rough: 0.4), at: (0, -0.37, 0.61), scale: (0.8, 1, 0.45), turn: (0.2, 0, 0))
    head.add(ball(0.105), dark, at: (0, -0.09, 0.72), scale: (1.25, 0.85, 0.75))
    head.add(ball(0.3), cream, at: (0, 0.38, 0.38), scale: (0.42, 0.9, 0.62), turn: (-0.6, 0, 0))
    eyes(head, x: 0.25, y: 0.07, z: 0.53, r: 0.115, closed: closed)
    // 통화용 헤드셋
    let set = clay(0xF5F6FA, rough: 0.3)
    head.add(ring(0.71, 0.035), set, at: (0, 0.02, 0.05), turn: (.pi / 2, 0, 0))
    head.add(ball(0.13), set, at: (0.76, 0.1, 0.16), scale: (0.6, 1, 1))
    head.add(pill(0.02, 0.5), set, at: (0.62, -0.18, 0.46), turn: (0.9, 0, 0.45))
    head.add(ball(0.05), dark, at: (0.47, -0.33, 0.62))
    // 목도리
    body.add(ring(0.36, 0.115), clay(0xF7C948), at: (0, 0.52, 0), scale: (1.1, 1, 1))
    body.add(ball(0.11), clay(0xEDB92E), at: (0.2, 0.45, 0.5), scale: (1.1, 0.9, 0.7))
}

struct Look {
    let build: (SCNNode, SCNNode, Bool) -> Void
    let clothes: UInt32
    let hands: UInt32
    let laptop: UInt32
}
let looks: [(String, Look)] = [
    ("cat", Look(build: cat, clothes: 0x37B5A0, hands: 0xF0A35E, laptop: 0x4A5166)),
    ("owl", Look(build: owl, clothes: 0x3C4C7C, hands: 0x8B6B52, laptop: 0xC9CDD8)),
    ("dog", Look(build: dog, clothes: 0xF0776A, hands: 0xE0A860, laptop: 0xE8E4F4)),
]

func scene(_ look: Look, _ pose: Pose) -> SCNScene {
    let scene = SCNScene()
    scene.background.contents = NSColor.clear
    let root = scene.rootNode
    let working = pose == .work1 || pose == .work2
    let step = pose == .work1 ? 1.0 : pose == .work2 ? -1.0 : 0

    let body = SCNNode()
    body.position = SCNVector3(0, 0.62, 0)
    root.addChildNode(body)
    let cloth = clay(look.clothes, rough: 0.8)
    body.add(pill(0.52, 1.42), cloth, at: (0, 0, 0), scale: (1.1, 1, 0.92))
    let head = SCNNode()
    head.position = SCNVector3(0, 1.72, 0.06)
    head.eulerAngles = SCNVector3(working ? 0.2 : 0.02, 0, working ? step * 0.035 : 0)
    root.addChildNode(head)
    look.build(head, body, pose == .blink)
    for s in [-1.0, 1.0] {
        let lift = working ? (s * step > 0 ? 0.075 : -0.01) : 0
        body.add(pill(0.17, 0.72), cloth, at: (s * 0.6, 0.0, 0.2), turn: (-0.85, 0, s * 0.2))
        body.add(ball(0.165), clay(look.hands), at: (s * 0.56, -0.13 + lift, 0.6), scale: (1, 0.85, 1.1))
    }

    // 노트북: 뒷면이 보이게
    let laptop = SCNNode()
    laptop.position = SCNVector3(0, 0.3, 0.95)
    root.addChildNode(laptop)
    let shell = clay(look.laptop, rough: 0.32, metal: 0.35)
    laptop.add(SCNBox(width: 1.3, height: 0.05, length: 0.8, chamferRadius: 0.025), shell, at: (0, -0.21, -0.25))
    let lid = laptop.add(SCNBox(width: 1.3, height: 0.8, length: 0.05, chamferRadius: 0.025), shell, at: (0, 0.18, 0.2), turn: (0.2, 0, 0))
    lid.add(ball(0.075), clay(0xFFFFFF, rough: 0.3), at: (0, 0, 0.026), scale: (1, 1, 0.12))

    func light(_ type: SCNLight.LightType, _ hex: UInt32, _ power: CGFloat, from p: (Double, Double, Double), shadow: Bool = false) {
        let l = SCNLight()
        l.type = type
        l.color = color(hex)
        l.intensity = power
        if shadow {
            l.castsShadow = true
            l.shadowMode = .deferred
            l.shadowSampleCount = 32
            l.shadowRadius = 9
            l.shadowMapSize = CGSize(width: 2048, height: 2048)
            l.shadowColor = NSColor(white: 0, alpha: 0.38)
        }
        let n = SCNNode()
        n.light = l
        n.position = SCNVector3(p.0, p.1, p.2)
        n.look(at: SCNVector3(0, 1, 0))
        root.addChildNode(n)
    }
    light(.directional, 0xFFF4E4, 950, from: (-3, 5, 5), shadow: true)
    light(.directional, 0xC9D6FF, 380, from: (4, 2, 4))
    light(.directional, 0xE3CFFF, 900, from: (2.5, 4, -4))
    // 부드러운 하늘빛 (환경 조명)
    scene.lightingEnvironment.contents = NSImage(size: NSSize(width: 256, height: 128), flipped: false) { rect in
        NSGradient(colors: [color(0x8F86B8), color(0xD9DDF2), color(0xFFFFFF)])!.draw(in: rect, angle: 90)
        return true
    }
    scene.lightingEnvironment.intensity = 0.95

    let camera = SCNNode()
    camera.camera = SCNCamera()
    camera.camera!.fieldOfView = 26
    camera.position = SCNVector3(0, 1.75, 6.4)
    camera.look(at: SCNVector3(0, 1.2, 0))
    camera.name = "camera"
    root.addChildNode(camera)
    return scene
}

let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "Resources/Characters")
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
for (name, look) in looks {
    for pose in Pose.allCases {
        let s = scene(look, pose)
        renderer.scene = s
        renderer.pointOfView = s.rootNode.childNode(withName: "camera", recursively: false)
        let image = renderer.snapshot(atTime: 0, with: CGSize(width: 560, height: 560), antialiasingMode: .multisampling4X)
        guard let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
            fatalError("그림을 만들지 못함: \(name)")
        }
        try png.write(to: output.appendingPathComponent("\(name)-\(pose.rawValue).png"))
    }
}

// 앱 아이콘
let icon = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: icon)
let plate = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
NSGradient(colors: [color(0x5B4FD6), color(0xB9A6FF)])!.draw(in: plate, angle: 90)
plate.addClip()
NSImage(contentsOf: output.appendingPathComponent("cat-idle.png"))!.draw(in: NSRect(x: 142, y: 90, width: 740, height: 740))
NSGraphicsContext.restoreGraphicsState()
try icon.representation(using: .png, properties: [:])!.write(to: output.deletingLastPathComponent().appendingPathComponent("AppIcon.png"))
print("완료: \(output.path)")
