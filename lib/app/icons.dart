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
  static const IconData lock = LucideIcons.lock;

  // Shape presets.
  static const IconData shapeRectangle = LucideIcons.square;
  static const IconData shapeRoundedRectangle = LucideIcons.squareRoundCorner;
  static const IconData shapeEllipse = LucideIcons.circle;
  static const IconData shapeTriangle = LucideIcons.triangle;
  static const IconData shapeStar = LucideIcons.star;
  static const IconData shapeArrow = LucideIcons.arrowRight;
  static const IconData shapeLine = LucideIcons.minus;
}
