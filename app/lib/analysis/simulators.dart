import 'dart:math';

import '../data/corporate_actions.dart';
import '../data/models.dart';

class SimPoint {
  final DateTime date;
  final double invested, value;
  SimPoint(this.date, this.invested, this.value);
}

class BacktestDividendCredit {
  final DateTime exDate, payDate, creditDate;
  final double eligibleShares, receivedAmount;
  final bool isOfficial;

  const BacktestDividendCredit({
    required this.exDate,
    required this.payDate,
    required this.creditDate,
    required this.eligibleShares,
    required this.receivedAmount,
    required this.isOfficial,
  });
}

class BacktestResult {
  final List<SimPoint> points;
  final double invested, finalValue, shares, dividends, fees;
  final double? cagr;
  final double maxDrawdown;
  final List<BacktestDividendCredit> dividendCredits;
  BacktestResult(
    this.points,
    this.invested,
    this.finalValue,
    this.shares,
    this.dividends,
    this.fees,
    this.cagr,
    this.maxDrawdown, {
    this.dividendCredits = const [],
  });
  int get officialPayments => dividendCredits.where((credit) => credit.isOfficial).length;
  int get estimatedPayments => dividendCredits.length - officialPayments;
  double get gain => finalValue - invested;
  double get gainPct => invested > 0 ? gain / invested * 100 : 0;
}

class _DividendPayment {
  final DateTime exDate, payDate;
  final double amount;
  final bool isOfficial;
  double eligibleShares = 0;

  _DividendPayment(this.exDate, this.payDate, this.amount, {required this.isOfficial});
}

/// « Et si j'avais investi… » : achat initial + versements mensuels (DCA)
/// sur l'historique réel, frais inclus, titres entiers uniquement (BRVM).
/// Les avis BRVM fixent les droits au détachement et le crédit au paiement.
/// Pour les exercices sans avis exploitable, le 1er juillet N+1 reste estimé.
class Backtest {
  static BacktestResult run(
    List<Candle> c, {
    required double initial,
    double monthly = 0,
    double feePct = 1.0,
    Map<int, double?> dividendsByYear = const {},
    List<Dividend> officialDividends = const [],
    bool includeEstimatedDividends = true,
    DateTime? priceBasisDate,
    bool reinvest = true,
  }) {
    if (c.isEmpty) return BacktestResult([], 0, 0, 0, 0, 0, null, 0);
    double cash = 0, divCash = 0, shares = 0, invested = 0, divs = 0, fees = 0;
    final pts = <SimPoint>[];
    final dividendCredits = <BacktestDividendCredit>[];
    final payments = _dividendSchedule(
      officialDividends,
      includeEstimatedDividends ? dividendsByYear : const {},
      priceBasisDate ?? c.last.date,
    );
    final byDetachment = [...payments]..sort((a, b) => a.exDate.compareTo(b.exDate));
    payments.sort((a, b) => a.payDate.compareTo(b.payDate));
    var nextEx = 0, nextPayment = 0;
    int? lastMonth;

    void buy(double px) {
      if (px <= 0) return;
      final q = (cash / (px * (1 + feePct / 100))).floorToDouble();
      if (q <= 0) return;
      final f = q * px * feePct / 100;
      cash -= q * px + f;
      fees += f;
      shares += q;
    }

    for (var i = 0; i < c.length; i++) {
      final k = c[i];
      final m = k.date.year * 12 + k.date.month;
      final session = DateTime(k.date.year, k.date.month, k.date.day);
      while (nextEx < byDetachment.length && !byDetachment[nextEx].exDate.isAfter(session)) {
        byDetachment[nextEx++].eligibleShares = shares;
      }
      if (i == 0) {
        cash += initial;
        invested += initial;
        buy(k.close);
        lastMonth = m;
      } else if (m != lastMonth) {
        lastMonth = m;
        if (monthly > 0) {
          cash += monthly;
          invested += monthly;
          buy(k.close);
        }
      }
      var paidToday = 0.0;
      while (nextPayment < payments.length && !payments[nextPayment].payDate.isAfter(session)) {
        final payment = payments[nextPayment++];
        if (payment.eligibleShares == 0) continue;
        final received = payment.eligibleShares * payment.amount;
        paidToday += received;
        dividendCredits.add(
          BacktestDividendCredit(
            exDate: payment.exDate,
            payDate: payment.payDate,
            creditDate: session,
            eligibleShares: payment.eligibleShares,
            receivedAmount: received,
            isOfficial: payment.isOfficial,
          ),
        );
      }
      divs += paidToday;
      if (paidToday > 0 && reinvest) {
        cash += paidToday;
        buy(k.close);
      } else {
        divCash += paidToday;
      }
      pts.add(SimPoint(k.date, invested, shares * k.close + cash + divCash));
    }
    final fv = pts.last.value;
    final years = c.last.date.difference(c.first.date).inDays / 365.25;
    double? cagr;
    if (years >= 0.5 && monthly == 0 && initial > 0) cagr = (pow(fv / initial, 1 / years) - 1) * 100;
    if (years >= 0.5 && monthly > 0) cagr = _irr(pts, initial, monthly, fv);
    // drawdown max du ratio valeur / capital investi (neutralise les versements)
    double peak = 0, mdd = 0;
    for (final p in pts) {
      if (p.invested <= 0) continue;
      final ratio = p.value / p.invested;
      peak = max(peak, ratio);
      if (peak > 0) mdd = min(mdd, ratio / peak - 1);
    }
    return BacktestResult(pts, invested, fv, shares, divs, fees, cagr, mdd * 100, dividendCredits: List.unmodifiable(dividendCredits));
  }

  static List<_DividendPayment> _dividendSchedule(List<Dividend> official, Map<int, double?> estimates, DateTime priceBasisDate) {
    final payments = <_DividendPayment>[];
    final coveredYears = <int>{};
    final seenDates = <(DateTime, DateTime)>{};
    for (final dividend in official) {
      final exDate = dividend.exDate;
      final payDate = dividend.payDate;
      if (exDate == null || payDate == null || payDate.isBefore(exDate)) continue;
      final amount = officialDividendOnPriceBasis(dividend, priceBasisDate);
      if (amount == null || !amount.isFinite || amount <= 0) continue;
      coveredYears.add(dividend.fiscalYear ?? payDate.year - 1);
      if (seenDates.add((exDate, payDate))) {
        payments.add(_DividendPayment(exDate, payDate, amount, isOfficial: true));
      }
    }
    for (final entry in estimates.entries) {
      final amount = entry.value;
      if (coveredYears.contains(entry.key) || amount == null || !amount.isFinite || amount <= 0) continue;
      final date = DateTime(entry.key + 1, 7, 1);
      payments.add(_DividendPayment(date, date, amount, isOfficial: false));
    }
    return payments;
  }

  /// TRI annualisé (approx. mensuelle) par dichotomie.
  static double? _irr(List<SimPoint> pts, double initial, double monthly, double fv) {
    final flows = <(double, double)>[]; // (années depuis début, flux)
    final t0 = pts.first.date;
    double prevInv = 0;
    for (final p in pts) {
      if (p.invested > prevInv) {
        flows.add((p.date.difference(t0).inDays / 365.25, -(p.invested - prevInv)));
        prevInv = p.invested;
      }
    }
    flows.add((pts.last.date.difference(t0).inDays / 365.25, fv));
    double npv(double r) => flows.fold(0.0, (s, f) => s + f.$2 / pow(1 + r, f.$1));
    double lo = -0.95, hi = 5;
    if (npv(lo).sign == npv(hi).sign) return null;
    for (var i = 0; i < 100; i++) {
      final mid = (lo + hi) / 2;
      if (npv(lo).sign == npv(mid).sign) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return (lo + hi) / 2 * 100;
  }
}

class ProjectionRow {
  final int year;
  final double invested, value, dividendsYear, dividendsCum;
  ProjectionRow(this.year, this.invested, this.value, this.dividendsYear, this.dividendsCum);
}

/// Projection d'épargne : capital + versements, croissance du cours et
/// rendement du dividende supposés constants (hypothèses, pas prévisions).
class Projection {
  static List<ProjectionRow> run({
    required double initial,
    required double monthly,
    required double priceGrowthPct,
    required double dividendYieldPct,
    required int years,
    bool reinvest = true,
  }) {
    final rows = <ProjectionRow>[];
    double value = initial, invested = initial, cum = 0;
    final gm = pow(1 + priceGrowthPct / 100, 1 / 12) - 1;
    for (var y = 1; y <= years; y++) {
      for (var m = 0; m < 12; m++) {
        value = value * (1 + gm) + monthly;
        invested += monthly;
      }
      final d = value * dividendYieldPct / 100;
      cum += d;
      if (reinvest) value += d;
      rows.add(ProjectionRow(y, invested, value, d, cum));
    }
    return rows;
  }
}
