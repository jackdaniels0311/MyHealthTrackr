import 'package:flutter/material.dart';
import 'app_colours.dart';

class AppTextStyles {
  static const String fontFamily = 'SourceSansPro';

  static TextStyle get headline => TextStyle(
    fontFamily: fontFamily,
    fontSize: 28,
    fontWeight: FontWeight.w700,
    color: AppColours.onDark,
    height: 1.15,
  );

  static TextStyle get brand => TextStyle(
    fontFamily: fontFamily,
    fontSize: 45,
    fontWeight: FontWeight.bold,
    color: AppColours.onDark,
  );

  static TextStyle get title => TextStyle(
    fontFamily: fontFamily,
    fontSize: 20,
    fontWeight: FontWeight.w600,
    color: AppColours.onDark,
    height: 1.2,
  );

  static TextStyle get body => TextStyle(
    fontFamily: fontFamily,
    fontSize: 16,
    fontWeight: FontWeight.w400,
    color: AppColours.onDark,
    height: 1.35,
  );

  static TextStyle get bodyMuted => TextStyle(
    fontFamily: fontFamily,
    fontSize: 16,
    fontWeight: FontWeight.w400,
    color: AppColours.textMuted,
    height: 1.35,
  );

  static TextStyle get label => TextStyle(
    fontFamily: fontFamily,
    fontSize: 13,
    fontWeight: FontWeight.w600,
    color: AppColours.onDark,
    letterSpacing: 0.2,
  );

  static TextStyle get button => TextStyle(
    fontFamily: fontFamily,
    fontSize: 16,
    fontWeight: FontWeight.w700,
    color: AppColours.onDark,
  );
}
