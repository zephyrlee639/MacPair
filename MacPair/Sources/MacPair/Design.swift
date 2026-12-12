import SwiftUI
import PairCore

let ocean = Color(red: 0.15, green: 0.38, blue: 0.94)
let mint = Color(red: 0.08, green: 0.62, blue: 0.64)
func pct(_ value: Double?) -> String { value.map { String(format: "%.0f%%", $0) } ?? "—" }
func gb(_ value: Double) -> String { String(format: "%.1f GB", value / 1e9) }
func rate(_ value: Double) -> String { value > 1e6 ? String(format: "%.1f MB/s", value/1e6) : String(format: "%.0f KB/s", value/1e3) }
struct Surface<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content.padding(22).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.primary.opacity(0.055), lineWidth: 1))
    }
}
struct BrandMark: View {
    var size: CGFloat = 40
    var body: some View {
        Group {
            if let url = Bundle.main.url(forResource: "BrandIcon", withExtension: "png"), let image = NSImage(contentsOf: url) { Image(nsImage: image).resizable().scaledToFit() }
            else { Image(systemName: "point.3.connected.trianglepath.dotted").resizable().scaledToFit().padding(size*0.18).foregroundStyle(.white).background(ocean, in: RoundedRectangle(cornerRadius: size*0.23)) }
        }.frame(width: size, height: size)
    }
}
struct Pill: View {
    let title: String
    var color: Color = ocean
    var body: some View { Text(title).font(.system(size: 10, weight: .semibold)).foregroundStyle(color).padding(.horizontal, 9).padding(.vertical, 5).background(color.opacity(0.09), in: Capsule()) }
}
