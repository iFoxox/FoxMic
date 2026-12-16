import SceneKit
import SwiftUI
import Testing
@testable import RemoteMic

@Suite("FoxMic 3D previews")
@MainActor
struct FoxRemoteModelTests {
    @Test func catalogHasDistinctModelsAndLabels() {
        let catalog = FoxRemoteGeometry.catalog
        #expect(catalog == [.rc003, .rc001, .appleSiriRemoteA2540, .appleSiriRemoteA2854])
        #expect(Set(catalog.map(FoxRemoteGeometry.code)).count == catalog.count)
        #expect(FoxRemoteGeometry.code(.unknown) == "Bluetooth")
    }

    @Test func onboardingThumbnailsReuseOneRenderPerModel() {
        _ = NSApplication.shared
        for kind in FoxRemoteGeometry.catalog {
            let image = FoxRemoteGeometry.thumbnail(kind)
            #expect(image.isValid)
            #expect(FoxRemoteGeometry.thumbnail(kind) === image)
        }
    }

    @Test func pairingRingsTrackBothKeysAndStopWhenConnected() throws {
        for kind in FoxRemoteGeometry.catalog {
            let scene = FoxRemoteGeometry.build(kind)
            let body = try #require(scene.rootNode.childNode(withName: "handset", recursively: false))
            FoxRemoteGeometry.setPairingKeys(in: scene, kind: kind, visible: true, animated: true)
            let pulse = try #require(body.childNode(withName: "pairing", recursively: false))
            #expect(pulse.hasActions)
            FoxRemoteGeometry.setPairingKeys(in: scene, kind: kind, visible: true, animated: true)
            #expect(body.childNode(withName: "pairing", recursively: false) === pulse)
            FoxRemoteGeometry.setPairingKeys(in: scene, kind: kind, visible: true, animated: false)
            let fixed = try #require(body.childNode(withName: "pairing", recursively: false))
            #expect(!fixed.hasActions)
            #expect(fixed.childNodes.count == 2)
            let keys = kind.isAppleSiriRemote ? ["chevron.left", "plus"] : ["house", "line.3.horizontal"]
            for key in keys {
                let mark = try #require(body.childNode(withName: "mark-" + key, recursively: false))
                let ring = try #require(fixed.childNode(withName: key, recursively: false))
                #expect(ring.position.x == mark.position.x)
                #expect(ring.position.y == mark.position.y)
                #expect(ring.position.z > mark.position.z)
            }
            FoxRemoteGeometry.setPairingKeys(in: scene, kind: kind, visible: false, animated: false)
            #expect(body.childNode(withName: "pairing", recursively: false) == nil)
        }
    }

    @Test func eachModelCanRotateAsOneWithoutMovingTheCamera() throws {
        for kind in FoxRemoteGeometry.catalog {
            let root = FoxRemoteGeometry.build(kind).rootNode
            let handset = try #require(root.childNode(withName: "handset", recursively: false))
            let camera = try #require(root.childNode(withName: "camera", recursively: false))
            #expect(camera.camera?.usesOrthographicProjection == true)
            for part in ["housing", "ring", "ok", "volume", "ir"] {
                #expect(handset.childNode(withName: part, recursively: true)?.geometry != nil)
            }
            let cover = handset.childNode(withName: "cover", recursively: true)
            #expect((cover != nil) == (kind == .rc001))
            #expect(handset.childNodes.filter { $0.name == "direction" }.count == 4)
            let usb = handset.childNode(withName: "usb-c", recursively: true)
            #expect((usb != nil) == (kind == .rc003 || kind == .appleSiriRemoteA2854))
            handset.eulerAngles.y = .pi
            #expect(camera.eulerAngles.y == 0)
        }
    }

    @Test func siriRemotePortsMatchTheirModelNumber() {
        for kind in [XiaomiRemoteModel.appleSiriRemoteA2540, .appleSiriRemoteA2854] {
            let root = FoxRemoteGeometry.build(kind).rootNode
            let usb = kind == .appleSiriRemoteA2854
            #expect(root.childNode(withName: "siri", recursively: true) != nil)
            #expect(root.childNode(withName: usb ? "usb-c" : "lightning", recursively: true) != nil)
            #expect(root.childNode(withName: usb ? "lightning" : "usb-c", recursively: true) == nil)
        }
    }

    @Test func housingsMatchProductProportions() throws {
        for (kind, millimetres) in [
            (XiaomiRemoteModel.rc001, SCNVector3(37,146.5,14.3)),
            (.rc003, SCNVector3(35,138,8.9)),
            (.appleSiriRemoteA2540, SCNVector3(35,136,9.25)),
            (.appleSiriRemoteA2854, SCNVector3(35,136,9.25))
        ] {
            let root = FoxRemoteGeometry.build(kind).rootNode
            let shell = try #require(root.childNode(withName:"housing", recursively:true))
            let a = shell.convertPosition(shell.boundingBox.min, to: root)
            let b = shell.convertPosition(shell.boundingBox.max, to: root)
            #expect(abs(abs(b.x-a.x)*10-millimetres.x) < 0.15)
            #expect(abs(abs(b.y-a.y)*10-millimetres.y) < 0.15)
            #expect(abs(abs(b.z-a.z)*10-millimetres.z) < 0.15)
        }
    }

    @Test func sceneOwnsDragsAndDoubleClickWithoutMovingWindow() throws {
        let view = FoxSceneSurface(frame:NSRect(x:0,y:0,width:440,height:400), options:nil)
        var delta = CGPoint.zero
        var reset = false
        view.rotate = { delta = CGPoint(x:$0,y:$1) }
        view.reset = { reset = true }
        func sample(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, _ clicks: Int = 1) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(with:type, location:CGPoint(x:x,y:y),
                modifierFlags:[], timestamp:0, windowNumber:0, context:nil, eventNumber:0,
                clickCount:clicks, pressure:1))
        }
        #expect(view.hitTest(CGPoint(x:120,y:150)) != nil)
        #expect(!view.mouseDownCanMoveWindow)
        view.mouseDown(with:try sample(.leftMouseDown,120,150))
        view.mouseDragged(with:try sample(.leftMouseDragged,175,74))
        #expect(delta == CGPoint(x:1,y:1))
        view.mouseUp(with:try sample(.leftMouseUp,175,74))
        view.mouseDown(with:try sample(.leftMouseDown,175,74,2))
        #expect(reset)
    }

    /// Optional product lineup for comparing all four meshes under one light rig.
    private func renderLineup(to directory: URL) throws {
        let scene = FoxRemoteGeometry.build(.rc003)
        let root = scene.rootNode
        root.childNode(withName:"handset", recursively:false)?.removeFromParentNode()
        let camera = try #require(root.childNode(withName:"camera", recursively:false))
        camera.camera?.orthographicScale = 9.1
        scene.background.contents = NSColor(srgbRed:0.94,green:0.945,blue:0.96,alpha:1)
        for (index, kind) in FoxRemoteGeometry.catalog.enumerated() {
            let product = FoxRemoteGeometry.build(kind).rootNode
            let mesh = try #require(product.childNode(withName:"handset", recursively:false))
            root.addChildNode(mesh)
            let x = CGFloat(index) * 6.7 - 10.05
            mesh.position = SCNVector3(x,0.68,0)
            mesh.eulerAngles = SCNVector3(-0.14,-0.36,-0.142)
            let label = SCNText(string:FoxRemoteGeometry.code(kind),extrusionDepth:0)
            label.font = .systemFont(ofSize: 40,weight:.semibold)
            label.flatness = 0.12
            label.firstMaterial?.lightingModel = .constant
            label.firstMaterial?.diffuse.contents = NSColor(white:0.21,alpha:1)
            let tag = SCNNode(geometry:label)
            let bounds = tag.boundingBox
            tag.pivot = SCNMatrix4MakeTranslation((bounds.min.x+bounds.max.x)/2,
                                                  (bounds.min.y+bounds.max.y)/2,0)
            tag.scale = SCNVector3(0.013,0.013,0.013)
            tag.position = SCNVector3(x,-7.76,0)
            root.addChildNode(tag)
        }
        let renderer = SCNRenderer(device:nil,options:nil)
        renderer.scene = scene
        renderer.pointOfView = camera
        let image = renderer.snapshot(atTime:0,with:CGSize(width:1800,height:1160),antialiasingMode:.multisampling4X)
        let data = try #require(image.tiffRepresentation)
        let bitmap = try #require(NSBitmapImageRep(data:data))
        let png = try #require(bitmap.representation(using:.png, properties:[:]))
        try png.write(to:directory.appendingPathComponent("FoxMic-Remotes.png"))
    }

    @Test func nativeViewRendersDistinctFrontBackAndPortViews() throws {
        _ = NSApplication.shared
        func surface(_ view: NSView) -> SCNView? {
            if let scene = view as? SCNView { return scene }
            for child in view.subviews {
                if let scene = surface(child) { return scene }
            }
            return nil
        }
        for kind in FoxRemoteGeometry.catalog {
            let host = NSHostingView(rootView: FoxRemoteModel(kind: kind, showsPortControl: true)
                .frame(width: 440, height: 400))
            host.frame = NSRect(x: 0, y: 0, width: 440, height: 400)
            host.layoutSubtreeIfNeeded()
            let view = try #require(surface(host))
            #expect(view.bounds.width > 0 && view.bounds.height > 0)
            let mesh = try #require(view.scene?.rootNode.childNode(withName: "handset", recursively: false))
            let renderer = SCNRenderer(device: nil, options: nil)
            renderer.scene = view.scene
            renderer.pointOfView = view.pointOfView
            func render(_ angle: SCNVector3) throws -> Data {
                mesh.eulerAngles = angle
                let frame = renderer.snapshot(atTime: 0, with: CGSize(width: 760, height: 1040),
                                              antialiasingMode: .multisampling4X)
                return try #require(frame.tiffRepresentation)
            }
            let angled = try render(mesh.eulerAngles)
            let front = try render(SCNVector3Zero)
            let back = try render(SCNVector3(0, CGFloat.pi, 0))
            let side = try render(SCNVector3(0, -CGFloat.pi/2, 0))
            renderer.pointOfView?.camera?.orthographicScale *= 0.41
            let bottom = try render(SCNVector3(-1.44, 0, -0.13))
            #expect(Set([front, back, bottom, side, angled]).count == 5)
            if let path = ProcessInfo.processInfo.environment["FOXMIC_MODEL_PREVIEW_DIR"] {
                let directory = URL(fileURLWithPath: path, isDirectory: true)
                for (label, data) in [("front", front), ("back", back), ("bottom", bottom),
                                      ("side", side), ("angled", angled)] {
                    let bitmap = try #require(NSBitmapImageRep(data: data))
                    let png = try #require(bitmap.representation(using: .png, properties: [:]))
                    try png.write(to: directory.appendingPathComponent("\(kind.rawValue)-\(label).png"))
                }
                if kind == FoxRemoteGeometry.catalog.last { try renderLineup(to: directory) }
            }
        }
    }
}
