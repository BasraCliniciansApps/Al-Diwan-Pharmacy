// Tokens taken from the running web page (style.css computed values).
import 'package:flutter/material.dart';

const navy = Color(0xFF0F1C38);
const gold = Color(0xFFF9A825);
const goldDark = Color(0xFFA85D08);
const goldSoft = Color(0xFFFFF3D6);
const bg = Color(0xFFF2F4F8);
const textMain = Color(0xFF0F172A);
const textSub = Color(0xFF5B6578);
const border = Color(0xFFDFE4EE);
const soft = Color(0xFFF5F7FB);
const danger = Color(0xFFE5484D);
const okGreen = Color(0xFF12A37A);
const amber = Color(0xFFF59E0B);
const priceColor = Color(0xFFB45309);
const titleGrey = Color(0xFFCBD5E1);

const body = 'Tajawal';
const ruqaa = 'ArefRuqaa';

TextStyle ts(double size, [FontWeight weight = FontWeight.w400, Color color = textMain, double? height]) => TextStyle(
      fontFamily: body,
      fontFamilyFallback: const ['TajawalLatin', 'Symbols'],
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: height,
    );

TextStyle rq(double size, Color color, [double height = 1.3]) => TextStyle(
      fontFamily: ruqaa,
      fontFamilyFallback: const ['ArefRuqaaLatin', 'Tajawal', 'Symbols'],
      fontSize: size,
      fontWeight: FontWeight.w700,
      color: color,
      height: height,
    );

Color hex(String s) => Color(0xFF000000 | int.parse(s.substring(1), radix: 16));

/// Form badge colours (style.css .badge-*).
(Color, Color) badgeColors(String cls) => switch (cls) {
      'badge-cream' => (hex('#e0f2fe'), hex('#0369a1')),
      'badge-oint' => (hex('#fef3c7'), hex('#92400e')),
      'badge-gel' => (hex('#ccfbf1'), hex('#0f766e')),
      'badge-oral' => (hex('#f3e8ff'), hex('#7e22ce')),
      'badge-syrup' => (hex('#fce7f3'), hex('#be185d')),
      'badge-wash' => (hex('#dcfce7'), hex('#15803d')),
      'badge-spray' => (hex('#e0e7ff'), hex('#4338ca')),
      'badge-inj' => (hex('#fee2e2'), hex('#b91c1c')),
      _ => (hex('#e5e7eb'), hex('#374151')),
    };

ThemeData appTheme() => ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: bg,
      fontFamily: body,
      fontFamilyFallback: const ['TajawalLatin', 'Symbols'],
      colorScheme: ColorScheme.fromSeed(seedColor: navy, primary: navy, surface: Colors.white),
      splashFactory: NoSplash.splashFactory,
    );
