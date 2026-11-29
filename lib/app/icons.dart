import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Every icon in the app, from Lucide. The only file that imports Lucide.
abstract final class FreenoteIcons {
  static const IconData addSlide = LucideIcons.squarePlus;
  static const IconData view = LucideIcons.layoutGrid;
  static const IconData zoom = LucideIcons.zoomIn;
  static const IconData format = LucideIcons.paintbrush;
  static const IconData animate = LucideIcons.sparkles;
  static const IconData document = LucideIcons.fileText;
  static const IconData notes = LucideIcons.stickyNote;
  static const IconData play = LucideIcons.play;
  static const IconData sidebarLeft = LucideIcons.panelLeft;
  static const IconData sidebarRight = LucideIcons.panelRight;

  // Insert and Arrange.
  static const IconData text = LucideIcons.type;
  static const IconData shape = LucideIcons.square;
  static const IconData image = LucideIcons.image;
  static const IconData group = LucideIcons.group;
  static const IconData ungroup = LucideIcons.ungroup;
  static const IconData bringToFront = LucideIcons.bringToFront;
  static const IconData sendToBack = LucideIcons.sendToBack;
  static const IconData bringForward = LucideIcons.arrowUp;
  static const IconData sendBackward = LucideIcons.arrowDown;
  static const IconData lock = LucideIcons.lock;
  static const IconData flipHorizontal = LucideIcons.flipHorizontal2;
  static const IconData flipVertical = LucideIcons.flipVertical2;
  static const IconData alignLeft = LucideIcons.alignStartVertical;
  static const IconData alignCenterH = LucideIcons.alignCenterVertical;
  static const IconData alignRight = LucideIcons.alignEndVertical;
  static const IconData alignTop = LucideIcons.alignStartHorizontal;
  static const IconData alignCenterV = LucideIcons.alignCenterHorizontal;
  static const IconData alignBottom = LucideIcons.alignEndHorizontal;
  static const IconData distributeH =
      LucideIcons.alignHorizontalDistributeCenter;
  static const IconData distributeV = LucideIcons.alignVerticalDistributeCenter;
  static const IconData minus = LucideIcons.minus;
  static const IconData plus = LucideIcons.plus;
  static const IconData chevronDown = LucideIcons.chevronDown;

  // Text and Image inspector.
  static const IconData bold = LucideIcons.bold;
  static const IconData italic = LucideIcons.italic;
  static const IconData underline = LucideIcons.underline;
  static const IconData textAlignLeft = LucideIcons.textAlignStart;
  static const IconData textAlignCenter = LucideIcons.textAlignCenter;
  static const IconData textAlignRight = LucideIcons.textAlignEnd;
  static const IconData textAlignJustify = LucideIcons.textAlignJustify;
  static const IconData indentDecrease = LucideIcons.listIndentDecrease;
  static const IconData indentIncrease = LucideIcons.listIndentIncrease;
  static const IconData crop = LucideIcons.crop;

  // Shape presets.
  static const IconData shapeRectangle = LucideIcons.square;
  static const IconData shapeRoundedRectangle = LucideIcons.squareRoundCorner;
  static const IconData shapeEllipse = LucideIcons.circle;
  static const IconData shapeTriangle = LucideIcons.triangle;
  static const IconData shapeStar = LucideIcons.star;
  static const IconData shapeArrow = LucideIcons.arrowRight;
  static const IconData shapeLine = LucideIcons.minus;
}
