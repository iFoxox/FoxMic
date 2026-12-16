import AppKit
import SceneKit
import SwiftUI

/// Device-local coordinates in centimetres. The glass, buttons and ports have
/// separate geometry so the front, sides and back remain visible when turned.
enum FoxRemoteGeometry {
    static let catalog: [XiaomiRemoteModel] = [.rc003, .rc001, .appleSiriRemoteA2540, .appleSiriRemoteA2854]

    static func code(_ kind: XiaomiRemoteModel) -> String {
        switch kind {
        case .rc003: "RC003"
        case .rc001: "RC001"
        case .appleSiriRemoteA2540: "A2540 · Lightning"
        case .appleSiriRemoteA2854: "A2854 · USB-C"
        case .chromecastVoiceRemote: "Chromecast"
        case .unknown: "Bluetooth"
        }
    }

    /// Use the printed key legends, rather than filled system controls.
    private static func legend(_ icon: String, ink: NSColor) -> NSImage {
        let w: CGFloat = icon == "xiaomi" ? 660 : 200
        let image = NSImage(size: CGSize(width: w, height: 200))
        image.lockFocus()
        defer { image.unlockFocus() }
        ink.set()
        let path = NSBezierPath()
        path.lineWidth = 13
        path.lineJoinStyle = .round
        path.lineCapStyle = .round
        func line(_ points: [(CGFloat, CGFloat)]) {
            for (i, p) in points.enumerated() {
                let point = NSPoint(x: p.0, y: p.1)
                if i == 0 { path.move(to: point) } else { path.line(to: point) }
            }
        }
        func title(_ string: String, _ size: CGFloat, _ weight: NSFont.Weight) {
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: weight),
                                                       .foregroundColor: ink]
            let text = NSAttributedString(string: string, attributes: attrs)
            let s = text.size()
            text.draw(at: NSPoint(x: (w-s.width)/2, y:(200-s.height)/2))
        }
        switch icon {
        case "plus", "minus":
            line([(32,100),(168,100)])
            if icon == "plus" { line([(100,32),(100,168)]) }
        case "power":
            path.appendArc(withCenter: NSPoint(x:100,y:94), radius:69, startAngle:128, endAngle:412)
            line([(100,101),(100,183)])
        case "mic":
            path.appendRoundedRect(NSRect(x:63,y:72,width:74,height:110),xRadius:37,yRadius:37)
            path.move(to:NSPoint(x:31,y:103))
            path.appendArc(withCenter:NSPoint(x:100,y:103),radius:69,startAngle:180,endAngle:360)
            line([(100,34),(100,9)])
        case "chevron.left": line([(132,171),(60,100),(132,29)])
        case "house": line([(33,106),(100,168),(167,106),(167,32),(33,32),(33,106)])
        case "line.3.horizontal":
            for y: CGFloat in [45,100,155] { line([(33,y),(167,y)]) }
        case "tv","mi-tv":
            path.appendRoundedRect(NSRect(x:13,y:icon == "tv" ? 53 : 36,width:174,height:115),
                                   xRadius:icon == "tv" ? 12 : 30,yRadius:icon == "tv" ? 12 : 30)
            if icon == "tv" { line([(66,28),(134,28)]) } else { title("TV",86,.semibold) }
        case "playpause":
            line([(13,155),(101,100),(13,45),(13,155)])
            for x: CGFloat in [136,181] { line([(x,48),(x,152)]) }
        case "N":
            path.lineWidth = 19
            line([(21,22),(21,175),(62,175),(140,80),(140,145)])
            line([(179,178),(179,25),(138,25),(60,120),(60,55)])
        case "xiaomi": title("xiaomi",176,.semibold)
        default:
            if let symbol = NSImage(systemSymbolName: icon, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 144, weight: .regular)) {
                let ratio = 182 / max(symbol.size.width,symbol.size.height)
                let size = CGSize(width:symbol.size.width*ratio,height:symbol.size.height*ratio)
                symbol.draw(in: NSRect(x:100-size.width/2,y:100-size.height/2,width:size.width,height:size.height))
                ink.setFill()
                NSRect(x:0,y:0,width:w,height:200).fill(using:.sourceIn)
            }
        }
        path.stroke()
        return image
    }

    /// Enclosure dimensions in centimetres, separate from the key travel.
    static func dimensions(_ model: XiaomiRemoteModel) -> SCNVector3 {
        switch model {
        case .rc001: return SCNVector3(3.70, 14.65, 1.43)
        case .rc003: return SCNVector3(3.50, 13.80, 0.89)
        case .appleSiriRemoteA2540, .appleSiriRemoteA2854: return SCNVector3(3.50, 13.60, 0.925)
        default: return SCNVector3(3.65, 13, 1.7)
        }
    }

    /// Lathe a shallow dished surface with a rolled edge. Normals follow
    /// the slope of the dish, keeping the highlight continuous while turning.
    private static func cap(_ r: CGFloat, height: CGFloat, dish: CGFloat) -> SCNGeometry {
        let count = 96
        let bevel = min(height*0.45, 0.038)
        var vertices: [SCNVector3] = []
        var normals: [SCNVector3] = []
        var indices: [Int32] = []
        func ring(_ radius: CGFloat, _ h: CGFloat, _ tilt: CGFloat) {
            let base = vertices.count
            for i in 0..<count {
                let a = CGFloat(i) * .pi * 2 / CGFloat(count)
                vertices.append(SCNVector3(radius*cos(a),radius*sin(a),h))
                normals.append(SCNVector3(sin(tilt)*cos(a),sin(tilt)*sin(a),cos(tilt)))
                guard base > 0 else { continue }
                let b = Int32(base+i), c = Int32(base+(i+1)%count), n = Int32(count)
                indices += [b-n,b,c,c,c-n,b-n]
            }
        }
        for i in 0...16 {
            let t = CGFloat(i)/16
            ring((r-bevel)*t,height-dish*(1-t*t),-atan(2*dish*t/(r-bevel)))
        }
        for i in 1...8 {
            let a = CGFloat(i) * .pi/16
            ring(r-bevel+bevel*sin(a),height-bevel+bevel*cos(a),a)
        }
        ring(r,0,.pi/2)
        let uv = vertices.map { CGPoint(x: $0.x/(2*r)+0.5, y: $0.y/(2*r)+0.5) }
        return SCNGeometry(sources: [SCNGeometrySource(vertices:vertices),SCNGeometrySource(normals:normals),
                                     SCNGeometrySource(textureCoordinates:uv)],
                           elements: [SCNGeometryElement(indices:indices,primitiveType:.triangles)])
    }

    static func build(_ kind: XiaomiRemoteModel) -> SCNScene {
        let scene = SCNScene()
        scene.background.contents = NSColor.clear
        let body = SCNNode()
        body.name = "handset"
        scene.rootNode.addChildNode(body)
        let apple = kind.isAppleSiriRemote
        let chrome = kind.isChromecastRemote
        let pro = kind == .rc003
        let size = dimensions(kind)
        let width = size.x, length = size.y, depth = size.z
        let z = depth / 2, end = length / 2
        let dark = NSColor(white: 0.135, alpha: 1)
        let black = NSColor(white: 0.028, alpha: 1)
        let silver = apple ? NSColor(srgbRed: 0.87, green: 0.88, blue: 0.90, alpha: 1)
            : NSColor(srgbRed: 0.85, green: 0.83, blue: 0.805, alpha: 1)

        func coat(_ color: NSColor, metal: Bool = false) -> SCNMaterial {
            let m = SCNMaterial()
            m.lightingModel = .blinn
            m.diffuse.contents = color
            m.specular.contents = NSColor(white: metal ? 0.37 : 0.20, alpha: 1)
            m.shininess = metal ? 0.64 : 0.32
            if metal {
                // Broad softbox plus two narrow strip lights, evaluated in view space
                // so the highlight tracks the edge of the housing as it turns.
                m.shaderModifiers = [.surface: """
                #pragma body
                float3 n = normalize(float3(_surface.normal));
                float3 p = float3(_surface.position);
                float u = n.x + 0.026 * p.x + 0.009 * p.y;
                float a = 0.76 + 0.037 * p.y + 0.012 * p.x;
                a *= 0.58 + 0.42 * abs(n.z);
                a += 0.48 * exp(-pow(abs(u + 0.58) * 9.0, 2.0));
                a += 0.67 * exp(-pow(abs(u - 0.39) * 10.0, 2.0));
                a -= 0.19 * exp(-pow(abs(u + 0.71) * 14.0, 2.0));
                float grain = fract(sin(dot(floor(p.xy*80.0), float2(12.9898,78.233))) * 43758.545);
                _surface.diffuse.rgb *= max(0.20, a + 0.026 * (grain-0.5));
                """]
            }
            return m
        }
        @discardableResult
        func node(_ geometry: SCNGeometry, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat,
                  _ color: NSColor, _ id: String = "", metal: Bool = false) -> SCNNode {
            let material = coat(color, metal: metal)
            if !metal && type(of: geometry) == SCNGeometry.self {
                // Soft shadow around the inset edge of the touch surface.
                let ring = id == "ring"
                material.shaderModifiers = [.surface: """
                #pragma body
                float2 uv = float2(_surface.diffuseTexcoord) * 2.0 - 1.0;
                float radial = length(uv);
                float face = 0.78 + 0.41 * uv.y - 0.14 * uv.x;
                float rim = smoothstep(0.94, 1.0, radial) * max(0.0, uv.y - uv.x * 0.45);
                float inset = \(ring ? "smoothstep(0.53, 0.89, radial)" : "1.0");
                _surface.diffuse.rgb *= max(0.28, face + rim) * (0.46 + 0.54 * inset);
                _surface.specular.rgb *= 0.68;
                """]
            }
            geometry.firstMaterial = material
            let n = SCNNode(geometry: geometry)
            n.name = id
            n.position = SCNVector3(x, y, z)
            body.addChildNode(n)
            return n
        }
        func rounded(_ w: CGFloat, _ h: CGFloat, _ d: CGFloat, _ r: CGFloat,
                     bevel: CGFloat = 0.012) -> SCNShape {
            let path = NSBezierPath(roundedRect: NSRect(x: -w/2, y: -h/2, width: w, height: h),
                                    xRadius: r, yRadius: r)
            path.flatness = 0.002
            let mesh = SCNShape(path: path, extrusionDepth: d)
            mesh.chamferRadius = min(bevel, d * 0.45)
            return mesh
        }
        func disc(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ color: NSColor,
                  base: CGFloat = 0, height: CGFloat = 0.09, name: String = "") {
            let mesh = SCNCylinder(radius: radius, height: height)
            mesh.radialSegmentCount = 96
            node(mesh, x, y, z + base + height / 2, color, name).eulerAngles.x = .pi / 2
        }
        func glyph(_ icon: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat,
                   color: NSColor = .white, lift: CGFloat = 0.112, reverse: Bool = false) {
            let texture = legend(icon, ink: color)
            let plane = SCNPlane(width: size, height: size * texture.size.height / texture.size.width)
            let n = node(plane, x, y, reverse ? -z-lift : z+lift, color, "mark-" + icon)
            if reverse { n.eulerAngles.y = .pi }
            let material = n.geometry?.firstMaterial
            material?.lightingModel = .constant
            material?.specular.contents = NSColor.black
            material?.diffuse.contents = texture
            material?.diffuse.mipFilter = .linear
            material?.diffuse.minificationFilter = .linear
            material?.writesToDepthBuffer = false
            n.renderingOrder = 2
        }
        func key(_ icon: String, _ x: CGFloat, _ y: CGFloat, _ radius: CGFloat,
                 _ color: NSColor? = nil, ink: NSColor = .white) {
            let flush = color == silver
            let height: CGFloat = flush ? 0.036 : 0.103
            disc(x, y, radius + 0.024, black, base: -0.012, height: 0.025)
            let surface = cap(radius,height:height,dish:flush ? 0.002 : 0.031)
            node(surface, x, y, z + 0.009, color ?? dark, icon, metal: flush)
            glyph(icon, x, y, radius * (radius < 0.48 ? 1.18 : apple ? 0.78 : 0.91),
                  color: ink, lift: height + 0.014)
        }
        func rocker(_ x: CGFloat, _ top: CGFloat, _ bottom: CGFloat, _ radius: CGFloat) {
            let h = top - bottom + 2*radius
            let y = (top + bottom)/2
            node(rounded(radius*2+0.046,h+0.046,0.028,radius+0.023), x,y,z,black)
            node(rounded(radius*2,h,0.096,radius,bevel:0.033), x,y,z+0.054,dark,"volume")
            if !apple {
                for cy in [top, bottom] {
                    node(cap(radius-0.016,height:0.036,dish:0.032),x,cy,z+0.069,dark)
                }
            }
            glyph("plus",x,top,radius*0.92)
            glyph("minus",x,bottom,radius*0.92)
        }
        if apple || chrome {
            node(rounded(width,length,depth,apple ? 0.62 : width/2,bevel:apple ? 0.09 : 0.45),
                 0,0,0,chrome ? .white : silver,"housing",metal:apple)
        } else {
            // Roll the long sides only. The end caps have a much smaller edge break.
            let shell = rounded(width,depth,length,pro ? 0.415 : 0.51,bevel:0.048)
            node(shell,0,0,0,silver,"housing",metal:true).eulerAngles.x = .pi/2
        }
        node(rounded(width*0.69,depth*0.65,0.018,0.14),0,end,0,black,"ir").eulerAngles.x = -.pi/2

        let cy = end - length * (chrome ? 0.157 : 0.21)
        let radius: CGFloat = apple ? 1.55 : chrome ? 1.38 : pro ? 1.44 : 1.49
        disc(0,cy,radius+0.028,black,height:0.023)
        node(cap(radius,height:0.091,dish:0.048),0,cy,z,dark,"ring")
        let pad = radius * (apple ? 0.56 : 0.51)
        disc(0,cy,pad+0.026,black,base:0.054,height:0.013)
        node(cap(pad,height:0.077,dish:0.023),0,cy,z+0.016,
             NSColor(white:0.155,alpha:1),"ok")
        for i in 0..<4 {
            let a = CGFloat(i) * .pi/2
            let d = radius * (apple ? 0.88 : 0.78)
            disc(cos(a)*d,cy+sin(a)*d,apple ? 0.037 : 0.043,apple ? .white : black,
                 base:0.063,height:apple ? 0.025 : 0.014,name:"direction")
        }
        if apple {
            key("power",1.04,6.08,0.294,silver,ink:black)
            node(rounded(0.213,0.081,0.018,0.038),0,6.08,z,black,"microphone")
            key("chevron.left",-0.75,1.64,0.605)
            key("tv",0.75,1.64,0.605)
            key("playpause",-0.75,0.16,0.605)
            key("speaker.slash",-0.75,-1.32,0.605)
            rocker(0.75,0.16,-1.32,0.592)
            node(rounded(0.38,1.48,0.05,0.19),width/2,3.94,0,black).eulerAngles.y = .pi/2
            node(rounded(0.348,1.436,0.09,0.174,bevel:0.03),width/2+0.03,3.94,0,
                 silver,"siri",metal:true).eulerAngles.y = .pi/2
            node(rounded(3.18,1.16,0.048,0.35),0,end-0.71,-z,black,"antenna")
            glyph("apple.logo",0,-0.28,1.09,color:.darkGray,lift:0.008,reverse:true)
        } else if chrome {
            for (index, icon) in ["chevron.left","mic.fill","house","speaker.slash","play.fill","tv","power","rectangle.on.rectangle"].enumerated() {
                key(icon, index.isMultiple(of: 2) ? -0.73 : 0.73, 2.22-CGFloat(index/2)*1.41,0.52,
                    index == 1 ? dark : .lightGray,ink:index == 1 ? .white : black)
            }
            node(rounded(0.4,1.9,0.11,0.2),width/2,2,0,.lightGray,"volume").eulerAngles.y = .pi/2
        } else {
            let top = end-length*0.061
            let r: CGFloat = pro ? 0.371 : 0.419
            key("power",-width*0.265,top,r,pro ? silver : dark,ink:pro ? black : .systemOrange)
            key("mic",width*0.265,top,r,pro ? silver : dark,ink:pro ? black : .white)
            let x = width*0.209, step = length*0.094
            let y = end-length*0.36
            key("chevron.left",-x,y,0.546)
            key("house",-x,y-step,0.546)
            key("line.3.horizontal",-x,y-2*step,0.546)
            key("mi-tv",x,y-2*step,0.546)
            rocker(x,y,y-step,0.546)
            glyph("N",0,-length*0.217,0.355,color:.darkGray,lift:0.009)
            glyph("xiaomi",0,-length*0.414,1.52,color:.darkGray,lift:0.009)
            if !pro {
                node(rounded(width-0.99,6.86,0.04,0.18),0,-3.85,-z,.darkGray,"cover")
                node(rounded(width-1.05,6.80,0.05,0.15),0,-3.85,-z,silver,metal:true)
                for j in 0..<3 {
                    node(rounded(0.65,0.032,0.014,0.016),0,-1.03-CGFloat(j)*0.105,-z-0.027,.gray)
                }
            }
        }
        if apple || pro {
            let usb = kind != .appleSiriRemoteA2540
            let w: CGFloat = usb ? 0.91 : 0.70
            let h: CGFloat = usb ? 0.306 : 0.206
            func endCap(_ w: CGFloat, _ h: CGFloat, _ x: CGFloat, _ offset: CGFloat,
                        _ color: NSColor, _ id: String = "") {
                node(rounded(w,h,0.018,h/2),x,-end-offset,0,color,id).eulerAngles.x = .pi/2
            }
            endCap(w+0.058,h+0.058,0,0.006,.gray)
            endCap(w,h,0,0.019,black,usb ? "usb-c" : "lightning")
            if usb { endCap(0.64,0.064,0,0.031,.darkGray,"tongue") }
            if apple {
                for x: CGFloat in [-1.41,1.41] {
                    endCap(0.156,0.156,x,0.006,.darkGray)
                    endCap(0.124,0.124,x,0.018,.gray)
                    endCap(0.067,0.067,x,0.032,.darkGray)
                }
            }
        }
        let camera = SCNNode()
        camera.name = "camera"
        camera.camera = SCNCamera()
        camera.camera?.usesOrthographicProjection = true
        camera.camera?.orthographicScale = length * 0.552
        camera.position.z = 26
        scene.rootNode.addChildNode(camera)
        func light(_ type: SCNLight.LightType, _ strength: CGFloat, _ x: CGFloat, _ y: CGFloat) {
            let source = SCNNode()
            source.light = SCNLight()
            source.light?.type = type
            source.light?.intensity = strength
            source.eulerAngles = SCNVector3(x, y, 0)
            scene.rootNode.addChildNode(source)
        }
        light(.ambient, 355, 0, 0)
        light(.directional, 830, -0.52, -0.65)
        light(.directional, 470, 0.36, 1.27)
        light(.directional, 600, -0.44, 3.04)
        return scene
    }

    // The list and lineup share stills so only the selected model needs a live Metal surface.
    @MainActor private static var thumbnails: [XiaomiRemoteModel: NSImage] = [:]

    @MainActor static func thumbnail(_ kind: XiaomiRemoteModel) -> NSImage {
        if let image = thumbnails[kind] { return image }
        let image = snapshot(kind, roll: -0.18, size: CGSize(width: 288, height: 480))
        thumbnails[kind] = image
        return image
    }

    /// Anchor both rings to the printed legends, including the top half of Apple's volume rocker.
    static func setPairingKeys(in scene: SCNScene, kind: XiaomiRemoteModel, visible: Bool, animated: Bool) {
        guard let handset = scene.rootNode.childNode(withName: "handset", recursively: false) else { return }
        let existing = handset.childNode(withName: "pairing", recursively: false)
        guard visible, catalog.contains(kind) else {
            existing?.removeFromParentNode()
            return
        }
        if let existing, existing.hasActions == animated { return }
        existing?.removeFromParentNode()
        let group = SCNNode()
        group.name = "pairing"
        let keys = kind.isAppleSiriRemote ? ["chevron.left", "plus"] : ["house", "line.3.horizontal"]
        for key in keys {
            guard let mark = handset.childNode(withName: "mark-" + key, recursively: false) else { return }
            let ring = SCNTorus(ringRadius: kind.isAppleSiriRemote ? 0.63 : 0.57, pipeRadius: 0.065)
            let material = SCNMaterial()
            material.lightingModel = .constant
            material.diffuse.contents = NSColor(srgbRed: 1, green: 0.32, blue: 0.04, alpha: 1)
            ring.firstMaterial = material
            let node = SCNNode(geometry: ring)
            node.name = key
            node.position = mark.position
            node.position.z += 0.025
            node.eulerAngles.x = .pi / 2
            group.addChildNode(node)
        }
        handset.addChildNode(group)
        if animated {
            let dim = SCNAction.fadeOpacity(to: 0.42, duration: 0.9)
            let brighten = SCNAction.fadeIn(duration: 0.9)
            dim.timingMode = .easeInEaseOut
            brighten.timingMode = .easeInEaseOut
            group.runAction(.repeatForever(.sequence([dim, brighten])))
        }
    }

    /// AppKit's offscreen image cache does not composite Metal layers.
    static func snapshot(_ kind: XiaomiRemoteModel, roll: CGFloat, size: CGSize,
                         showsPairingKeys: Bool = false) -> NSImage {
        let renderer = SCNRenderer(device: nil, options: nil)
        let scene = build(kind)
        setPairingKeys(in: scene, kind: kind, visible: showsPairingKeys, animated: false)
        renderer.scene = scene
        renderer.pointOfView = scene.rootNode.childNode(withName:"camera",recursively:false)
        scene.rootNode.childNode(withName:"handset",recursively:false)?.eulerAngles = SCNVector3(-0.14,-0.36,roll)
        return renderer.snapshot(atTime:0,with:size,antialiasingMode:.multisampling4X)
    }
}

final class FoxSceneSurface: SCNView {
    override var isOpaque: Bool { false }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    private var previous: NSPoint?
    var rotate: ((CGFloat, CGFloat) -> Void)?
    var reset: (() -> Void)?

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .openHand)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            previous = nil
            reset?()
        } else {
            previous = event.locationInWindow
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = previous else { return }
        let next = event.locationInWindow
        rotate?((next.x-start.x)/55, (start.y-next.y)/76)
        previous = next
    }

    override func mouseUp(with event: NSEvent) {
        previous = nil
    }
}

private struct FoxRemoteScene: NSViewRepresentable {
    let kind: XiaomiRemoteModel
    @Binding var yaw: CGFloat
    @Binding var pitch: CGFloat
    let roll: CGFloat
    let showsPairingKeys: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> FoxSceneSurface {
        let view = FoxSceneSurface(frame: .zero, options: nil)
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        view.rendersContinuously = false
        view.allowsCameraControl = false
        return view
    }

    func updateNSView(_ view: FoxSceneSurface, context: Context) {
        view.rotate = { dx, dy in
            yaw = (yaw + dx).truncatingRemainder(dividingBy: .pi * 2)
            pitch = min(1.44, max(-1.44, pitch + dy))
        }
        view.reset = { yaw = -0.36; pitch = -0.14 }
        if view.scene?.rootNode.name != kind.rawValue {
            view.scene = FoxRemoteGeometry.build(kind)
            view.scene?.rootNode.name = kind.rawValue
            view.pointOfView = view.scene?.rootNode.childNode(withName: "camera", recursively: false)
        }
        let body = view.scene?.rootNode.childNode(withName: "handset", recursively: false)
        if let scene = view.scene {
            FoxRemoteGeometry.setPairingKeys(in: scene, kind: kind, visible: showsPairingKeys, animated: !reduceMotion)
            view.isPlaying = showsPairingKeys && !reduceMotion
        }
        body?.eulerAngles = SCNVector3(pitch, yaw, roll)
        let scale = FoxRemoteGeometry.dimensions(kind).y * 0.552
        let zoom = max(0, min(1, (-pitch - 1.16) / 0.28)) * max(0, 1 - abs(sin(yaw))*3)
        view.pointOfView?.camera?.orthographicScale = scale * (1 - 0.59 * zoom)
    }
}

struct FoxRemoteModel: View {
    let kind: XiaomiRemoteModel
    var roll: CGFloat = -0.28
    var showsPortControl = false
    var showsPairingKeys = false
    private static let onboardingScreenshot = ProcessInfo.processInfo.environment["REMOTE_MIC_ONBOARDING_SCREENSHOT_DIR"] != nil
    @State private var yaw: CGFloat = -0.36
    @State private var pitch: CGFloat = -0.14

    var body: some View {
        ZStack {
            if kind == .unknown {
                Image(systemName: "appletvremote.gen4").font(.system(size: 75)).foregroundStyle(.secondary)
            } else if SettingsVisualRenderingPolicy.isScreenshotHarness || Self.onboardingScreenshot {
                Image(nsImage: FoxRemoteGeometry.snapshot(
                    kind, roll: roll, size: Self.onboardingScreenshot
                        ? CGSize(width: 640, height: 900) : CGSize(width: 372, height: 500),
                    showsPairingKeys: showsPairingKeys
                ))
                    .resizable().scaledToFit()
                    .shadow(color: .black.opacity(0.23), radius: 6, x: 8, y: 10)
            } else {
                FoxRemoteScene(kind: kind, yaw: $yaw, pitch: $pitch, roll: roll, showsPairingKeys: showsPairingKeys)
                    .shadow(color: .black.opacity(0.23), radius: 6, x: 8, y: 10)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(Text(FoxRemoteGeometry.code(kind)))
        .accessibilityAdjustableAction { direction in
            yaw += direction == .increment ? 0.35 : -0.35
        }
        .help("fox.remote.drag")
        .overlay(alignment: .bottomTrailing) {
            if showsPortControl && (kind.isAppleSiriRemote || kind == .rc003) {
                Button {
                    yaw = pitch < -1.3 ? -0.36 : 0
                    pitch = pitch < -1.3 ? -0.14 : -1.44
                } label: {
                    Label(pitch < -1.3 ? "fox.front" : "fox.port", systemImage: "rotate.3d")
                }.buttonStyle(FoxButton()).padding(10)
            }
        }
    }
}
