import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

final _n0 = NumberFormat.decimalPattern('fr_FR');

String fcfa(num? v, {bool sign = false}) {
  if (v == null) return '—';
  final s = _n0.format(v.round());
  return '${sign && v > 0 ? '+' : ''}$s FCFA';
}

String n0(num? v) => v == null ? '—' : _n0.format(v.round());

final _n2 = NumberFormat('#,##0.00', 'fr_FR');

/// Indice avec séparateur de milliers : 12 345,67
String n2(num? v) => v == null ? '—' : _n2.format(v);

/// Durée d'animation, nulle si l'utilisateur a désactivé les animations
/// (Android : Accessibilité > Supprimer les animations).
Duration motion(BuildContext context, int ms) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false ? Duration.zero : Duration(milliseconds: ms);

String pct(num? v, {int d = 2}) =>
    v == null ? '—' : '${v > 0 ? '+' : ''}${v.toStringAsFixed(d).replaceAll('.', ',')} %';

String bigF(num? v) {
  if (v == null) return '—';
  if (v.abs() >= 1e12) return '${(v / 1e12).toStringAsFixed(2)} T FCFA';
  if (v.abs() >= 1e9) return '${(v / 1e9).toStringAsFixed(1)} Md FCFA';
  if (v.abs() >= 1e6) return '${(v / 1e6).toStringAsFixed(1)} M FCFA';
  return fcfa(v);
}

Color changeColor(num? v) => v == null || v == 0
    ? const Color(0xFF94A3B8)
    : v > 0
        ? const Color(0xFF16A34A)
        : const Color(0xFFDC2626);

String dmy(DateTime? d) => d == null ? '—' : DateFormat('dd/MM/yyyy').format(d);
