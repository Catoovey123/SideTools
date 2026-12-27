import SwiftUI
struct SidetoolsExtraToolsView: View {
 @State private var text=""
 var body: some View { List {
  Section("Quick tools") {
   TextField("Text", text:$text)
   LabeledContent("Characters", value:"\(text.count)")
   LabeledContent("Words", value:String(text.split(separator:" ").count))
   Button("UPPERCASE"){text=text.uppercased()}
   Button("lowercase"){text=text.lowercased()}
   Button("Reverse"){text=String(text.reversed())}
  }
  Section("Random") {
   Button("Coin flip"){text=Bool.random() ? "Heads" : "Tails"}
   Button("Dice"){text="\(Int.random(in:1...6))"}
   Button("Random 1-100"){text="\(Int.random(in:1...100))"}
  }
 }.navigationTitle("Extra Tools") }
}
