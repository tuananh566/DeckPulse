import SwiftUI
import UIKit

struct WallpaperBackgroundView: View {
    let image: UIImage?
    let fallbackColor: Color
    let scaleMode: String
    let dimOpacity: Double
    let blurRadius: Double

    var body: some View {
        ZStack {
            fallbackColor

            if let image {
                GeometryReader { geo in
                    Group {
                        if blurRadius > 0.2 {
                            Image(uiImage: image)
                                .resizable()
                                .aspectRatio(contentMode: scaleMode == "fit" ? .fit : .fill)
                                .frame(width: geo.size.width, height: geo.size.height)
                                .clipped()
                                .blur(radius: CGFloat(blurRadius))
                                .clipped()
                        } else {
                            Image(uiImage: image)
                                .resizable()
                                .aspectRatio(contentMode: scaleMode == "fit" ? .fit : .fill)
                                .frame(width: geo.size.width, height: geo.size.height)
                                .clipped()
                        }
                    }
                }

                if dimOpacity > 0.005 {
                    Color.black.opacity(min(max(0, dimOpacity), 0.90))
                }
            }
        }
        .ignoresSafeArea()
    }
}
