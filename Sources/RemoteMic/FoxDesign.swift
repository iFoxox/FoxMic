import AppKit
import SwiftUI

enum FoxStyle {
    static let orange = Color(red: 0.96, green: 0.35, blue: 0.135)
    static let accent = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua,.darkAqua]) == .darkAqua ?
            NSColor(srgbRed: 1, green: 0.59, blue: 0.38, alpha: 1) :
            NSColor(srgbRed: 0.82, green: 0.26, blue: 0.07, alpha: 1)
    })
    static let secondary = Color.primary.opacity(0.045)
    static let border = Color.primary.opacity(0.095)
    static let background = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua,.darkAqua]) == .darkAqua ?
            NSColor(srgbRed: 0.116,green: 0.124,blue: 0.156,alpha: 1) : NSColor.white
    })
    static let sidebar = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua,.darkAqua]) == .darkAqua ?
            NSColor(srgbRed: 0.095,green: 0.102,blue: 0.13,alpha: 1) :
            NSColor(srgbRed: 0.965,green: 0.965,blue: 0.974,alpha: 1)
    })
}

extension View {
    func foxPanel(_ padding: CGFloat = 20) -> some View {
        let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
        return self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(FoxStyle.background, in: shape)
            .background(shape.fill(.black.opacity(0.045)).shadow(color: .black.opacity(0.29), radius: 3, y: 2))
            .overlay(shape.strokeBorder(FoxStyle.border, lineWidth: 1))
    }
}
struct FoxButton: ButtonStyle {
    var prominent = false
    var pill = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, prominent ? 16 : 12)
            .frame(height: prominent ? 37 : 33)
            .foregroundStyle(prominent ? Color.white : Color.primary)
            .background(prominent ? FoxStyle.orange : FoxStyle.secondary,
                        in: RoundedRectangle(cornerRadius: pill ? 22 : 10, style: .continuous))
            .opacity(enabled ? configuration.isPressed ? 0.75 : 1 : 0.48)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.13), value: configuration.isPressed)
    }
}

struct FoxTile: View {
    let symbol: String
    var color = FoxStyle.orange
    var body: some View {
        Image(systemName: symbol).font(.system(size: 16, weight: .medium))
            .foregroundColor(color).frame(width: 32, height: 32)
            .background(color.opacity(0.105), in: RoundedRectangle(cornerRadius: 9))
    }
}

/// Cache one deterministic landscape for each appearance. Audio events never
/// rebuild the scenery or change the texture of the mountains.
enum FoxLandscape {
    static let day = make(night: false)
    static let dusk = make(night: true)
    private static func make(night: Bool) -> NSImage {
        let size = NSSize(width: 1100, height: 320)
        let image = NSImage(size: size)
        image.lockFocusFlipped(true)
        defer { image.unlockFocus() }
        let c = NSGraphicsContext.current!.cgContext
        var seed = 2410
        func random() -> CGFloat {
            seed = seed * 16807 % 2147483647
            return CGFloat(seed) / 2147483647
        }
        func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
            NSColor(srgbRed: CGFloat(hex >> 16)/255, green: CGFloat((hex >> 8) & 255)/255,
                    blue: CGFloat(hex & 255)/255, alpha: alpha).cgColor
        }
        func gradient(_ colors: [CGColor], from: CGPoint, to: CGPoint) {
            if let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                  colors: colors as CFArray, locations: nil) {
                c.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation,.drawsAfterEndLocation])
            }
        }
        func dot(_ x: CGFloat,_ y: CGFloat,_ radius: CGFloat,_ ink: CGColor) {
            c.setFillColor(ink)
            c.fillEllipse(in: CGRect(x:x-radius,y:y-radius,width:2*radius,height:2*radius))
        }
        gradient((night ? [0x252950,0x626299,0xf3918d] : [0xffbea1,0xffcf9f,0xffdfad,0xfff1ce]).map { color($0) },
                 from:.zero,to:CGPoint(x:0,y:250))
        if night {
            for _ in 0..<140 { dot(random()*1100,random()*140,random()*1.15,color(0xfff9e0,0.64)) }
        }
        let glow = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                              colors: [color(0xffffdd,night ? 0.28 : 0.82),color(0xffebae,0)] as CFArray, locations: nil)!
        let sun = CGPoint(x:693,y:115)
        c.drawRadialGradient(glow, startCenter: sun, startRadius: 0, endCenter: sun, endRadius: 217, options: [])
        dot(693,115,53,color(0xfffce4))
        func pine(_ x: CGFloat,_ y: CGFloat,_ height: CGFloat) {
            guard height > 2 else { return }
            c.move(to: CGPoint(x:x,y:y-height))
            for side: CGFloat in [1,-1] {
                let w = side * max(0.9,height*0.17)
                for j in 1...11 {
                    let a = CGFloat(side > 0 ? j : 12-j) / 11
                    c.addLine(to: CGPoint(x:x+w*(0.6+random()*0.5)*a,y:y-height*(1-a*0.95)))
                    c.addLine(to: CGPoint(x:x+w*0.34*a,y:y-height*(1-a*0.91)))
                }
            }
            c.closePath()
        }
        func ridge(_ pts: [CGFloat], _ ink: Int, trees: CGFloat = 0, haze: Int? = nil) {
            var h = (0...1100).map { x -> CGFloat in
                let t = CGFloat(x) * CGFloat(pts.count-1) / 1100
                let i = min(Int(t),pts.count-2)
                return pts[i] + (pts[i+1]-pts[i]) * (t-CGFloat(i))
            }
            var amplitude: CGFloat = 10
            for step in [24,12,6,3,1] {
                var a: CGFloat = 0, b: CGFloat = 0
                for x in h.indices {
                    if x % step == 0 { a = b; b = random()-0.5 }
                    h[x] += amplitude*(a+(b-a)*CGFloat(x%step)/CGFloat(step))
                }
                amplitude *= 0.57
            }
            c.setFillColor(color(ink))
            c.move(to: .init(x:0,y:320))
            for (x,y) in h.enumerated() { c.addLine(to:CGPoint(x:CGFloat(x),y:y)) }
            c.addLine(to: CGPoint(x:1100,y:320));c.closePath()
            if trees > 0 {
                var x: CGFloat = 0
                while x < 1100 {
                    let f = random()
                    pine(x,h[Int(x)]+3,trees*(0.12+f*f*f*1.1)*min(1,abs(x-693)/330))
                    x += 1+random()*trees*0.16
                }
            }
            if let haze {
                c.saveGState();c.clip()
                gradient([color(ink),color(haze)],from:.init(x:0,y:115),to:.init(x:0,y:244))
                c.restoreGState()
            } else { c.fillPath() }
        }
        let peaks: [[CGFloat]] = [
            [150,163,147,143,151,142,153,116,153,179,168,144,160,130,134,108,132,99,84,110,69],
            [174,163,181,162,167,139,165,173,160,135,159,154,171,180,148,172,156,117,154,109,97],
            [160,165,175,156,183,165,182,173,155,165,187,192,182,203,189,167,154,160,169,142,138],
            [184,171,170,180,174,200,195,172,194,199,183,203,212,222,205,188,199,180,167,187,183],
            [214,199,177,206,210,215,228,206,199,211,217,231,239,237,235,220,199,217,203,174,149]
        ]
        let colors = night ? [0x9984a5,0x866f9d,0x68628e,0x524c79,0x413b65] : [0xffc48b,0xf9a572,0xec855f,0xda6560,0xad515a]
        for (i,p) in peaks.enumerated() {
            ridge(p,colors[i],trees:i > 2 ? 8 : 0,haze:night ? 0xa588aa : i < 3 ? 0xffde9f : 0xed8b6e)
        }
        c.saveGState()
        c.clip(to: CGRect(x:0,y:238,width:1100,height:82))
        gradient([color(night ? 0xab879d : 0xffd096),color(night ? 0x504777 : 0xeda183)],
                 from:.init(x:0,y:238),to:.init(x:0,y:320))
        for _ in 0..<360 {
            let y = 238+random()*86
            let x = 693+(random()-0.5)*(68+(y-238)*2.7)
            c.setFillColor(color(0xffedbc,night ? 0.25 : 0.55))
            c.fill(CGRect(x:x,y:y,width:random()*40,height:0.4+random()*1.9))
        }
        c.restoreGState()
        ridge([220,215,218,217,215,221,231,199,210,234,248,267,281,310,347,312,253,244,211,204,176],night ? 0x363761 : 0xa04e58,trees:16)
        ridge([222,236,216,214,224,230,224,236,247,257,285,303,334,365,347,300,277,269,245,224,200],night ? 0x27294d : 0x74394c,trees:34)
        ridge([254,246,249,258,256,274,282,288,300,320,338,350,360,365,366,364,328,294,280,266,257],night ? 0x191e38 : 0x422c43,trees:76)
        for _ in 0..<20 { let x = 978+random()*139;pine(x,320,30+(x-978)*random()) }
        c.fillPath()
        let veil = night ? [color(0x222538),color(0x242539,0.99),color(0x282a44,0.91),color(0x35375f,0.46),color(0x5c5060,0)] :
            [color(0xfff5e9),color(0xfff2e4,0.99),color(0xfff0de,0.92),color(0xffe7cb,0.65),color(0xffd9ad,0)]
        gradient(veil,from:.zero,to:.init(x:655,y:0))
        c.setStrokeColor(color(night ? 0xffe7c7 : 0x783c36))
        for (x,y,s): (CGFloat,CGFloat,CGFloat) in [(565,67,1),(587,58,0.69),(602,77,0.55),(532,82,0.5),(551,88,0.62)] {
            c.setLineWidth(s*1.55)
            c.move(to:.init(x:x-s*9,y:y-s*4))
            c.addQuadCurve(to:.init(x:x,y:y),control:.init(x:x-s*3,y:y-s*4))
            c.addQuadCurve(to:.init(x:x+s*9,y:y-s*6),control:.init(x:x+s*3,y:y-s*5))
            c.strokePath()
        }
        return image
    }
}
