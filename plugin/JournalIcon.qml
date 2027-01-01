import QtQuick
import QtQuick.Shapes

// Minimal Moleskine journal icon drawn on a 14x14 pixel grid to match the C2
// app icon: bound cover with spine, overhanging elastic strap, peeking pages,
// and an optional today dot.
Item {
  id: root

  property color color
  property color dotColor: color
  property bool writtenToday: false

  Shape {
    width: 14
    height: 14
    scale: root.width / 14
    transformOrigin: Item.TopLeft
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
      fillColor: root.color
      fillRule: ShapePath.OddEvenFill
      strokeWidth: -1
      PathSvg {
        // Bound hardcover with a solid spine and clean blank cover cutout.
        path: "M2.3 1.4 H9.1 Q10.5 1.4 10.5 2.8 V11.2 Q10.5 12.6 9.1 12.6 H2.3 Q1.5 12.6 1.5 11.8 V2.2 Q1.5 1.4 2.3 1.4 Z"
          + " M3.5 2.7 V11.3 H8.0 V2.7 Z"
      }
    }

    ShapePath {
      fillColor: root.color
      strokeWidth: -1
      PathSvg {
        // Vertical elastic strap overhanging the top and bottom cover edges.
        path: "M8.65 0.5 H8.85 Q9.5 0.5 9.5 1.15 V12.85 Q9.5 13.5 8.85 13.5 H8.65 Q8.0 13.5 8.0 12.85 V1.15 Q8.0 0.5 8.65 0.5 Z"
      }
    }

    ShapePath {
      fillColor: root.color
      strokeWidth: -1
      PathSvg {
        // Peeking page block along the right fore-edge.
        path: "M11.4 2.6 H11.65 Q12.5 2.6 12.5 3.45 V10.55 Q12.5 11.4 11.65 11.4 H11.4 Z"
      }
    }
  }

  Rectangle {
    visible: root.writtenToday
    width: Math.max(4, Math.round(root.width * 0.3))
    height: width
    radius: width / 2
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.rightMargin: -1
    anchors.bottomMargin: -1
    color: root.dotColor
  }
}
