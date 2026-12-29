import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum DrawingKind { horizontal, trend, fibonacci, text }

class ChartAnchor {
  final DateTime date;
  final double price;
  const ChartAnchor(this.date, this.price);
  bool get valid => price.isFinite && price > 0;
  Map<String, Object> toJson() => {'date': date.millisecondsSinceEpoch, 'price': price};
  factory ChartAnchor.fromJson(Map<String, dynamic> j) =>
      ChartAnchor(DateTime.fromMillisecondsSinceEpoch(j['date'] as int, isUtc: true), (j['price'] as num).toDouble());
}

class ChartDrawing {
  final DrawingKind kind;
  final ChartAnchor start, end;
  final String text;
  const ChartDrawing(this.kind, this.start, this.end, {this.text = ''});
  bool get valid => start.valid && end.valid && text.length <= 160;
  Map<String, Object> toJson() => {'kind': kind.name, 'start': start.toJson(), 'end': end.toJson(), 'text': text};
  factory ChartDrawing.fromJson(Map<String, dynamic> j) => ChartDrawing(
    DrawingKind.values.byName(j['kind'] as String),
    ChartAnchor.fromJson(j['start'] as Map<String, dynamic>),
    ChartAnchor.fromJson(j['end'] as Map<String, dynamic>),
    text: j['text'] as String? ?? '',
  );
}

/// Un document local indépendant par symbole, sans toucher aux portefeuilles.
class ChartDrawings extends ChangeNotifier {
  final String symbol;
  ChartDrawings(this.symbol);
  bool _disposed = false;
  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_disposed) {
      super.notifyListeners();
    }
  }

  List<ChartDrawing> _drawings = [];
  List<ChartDrawing> get drawings => List.unmodifiable(_drawings);
  final List<List<ChartDrawing>> _undo = [];
  String? error;
  Future<void> _pending = Future.value();
  String get storageKey => 'brvm.chart.drawings.v1.${Uri.encodeComponent(symbol)}';
  Future<void> load() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(storageKey);
      if (raw != null) {
        final rows = jsonDecode(raw) as List;
        final result = <ChartDrawing>[];
        for (final row in rows) {
          try {
            final drawing = ChartDrawing.fromJson(row as Map<String, dynamic>);
            if (drawing.valid) {
              result.add(drawing);
            }
          } catch (_) {
            /* Une entrée endommagée n'efface pas les autres. */
          }
        }
        _drawings = result;
      }
      error = null;
    } catch (_) {
      error = 'Tracés locaux illisibles. Les données de cours sont intactes.';
    }
    notifyListeners();
  }

  bool get canUndo => _undo.isNotEmpty;
  void _snapshot() {
    _undo.add(List.of(_drawings));
    if (_undo.length > 50) {
      _undo.removeAt(0);
    }
  }

  Future<void> _save() {
    final payload = jsonEncode(_drawings.map((d) => d.toJson()).toList());
    // Sérialiser les écritures pour qu'un glissement rapide ne restaure pas un ancien état.
    _pending = _pending.then((_) async {
      try {
        final ok = await (await SharedPreferences.getInstance()).setString(storageKey, payload);
        error = ok ? null : 'Sauvegarde locale impossible. Réessayez.';
      } catch (_) {
        error = 'Sauvegarde locale impossible. Réessayez.';
      }
      notifyListeners();
    });
    notifyListeners();
    return _pending;
  }

  Future<void> retrySave() => _save();
  Future<void> add(ChartDrawing d) async {
    if (!d.valid) {
      return;
    }
    _snapshot();
    _drawings.add(d);
    await _save();
  }

  Future<void> replace(int index, ChartDrawing d) async {
    if (!d.valid || index < 0 || index >= _drawings.length) {
      return;
    }
    _snapshot();
    _drawings[index] = d;
    await _save();
  }

  Future<void> remove(int index) async {
    if (index < 0 || index >= _drawings.length) {
      return;
    }
    _snapshot();
    _drawings.removeAt(index);
    await _save();
  }

  Future<void> undo() async {
    if (!canUndo) {
      return;
    }
    _drawings = _undo.removeLast();
    await _save();
  }
}
