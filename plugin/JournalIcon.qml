import QtQuick
import QtQuick.Shapes

// Minimal journal icon drawn on a 14x14 pixel grid with an optional today dot.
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
        // Book outline with spine crease and inner cutout + bookmark ribbon.
        path: "M2.5 1 H11.5 Q12.5 1 12.5 2 V12 Q12.5 13 11.5 13 H2.5 Q1.5 13 1.5 12 V2 Q1.5 1 2.5 1 Z"
          + " M4.5 2.4 V11.6 H11.1 V2.4 H10 V6.2 L8.7 5.2 L7.4 6.2 V2.4 Z"
          + " M5.8 7.8 H9.8 V8.8 H5.8 Z"
          + " M5.8 9.8 H8.6 V10.8 H5.8 Z"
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
