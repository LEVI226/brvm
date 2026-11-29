// Vérification périodique en arrière-plan (Android WorkManager) : l'app
// peut être fermée, Android lance la tâche environ toutes les N minutes
// (minimum 15, regroupé par le système pour économiser la batterie).
import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:workmanager/workmanager.dart';

import 'engine.dart';

const kAlertTask = 'brvm-alert-check';

@pragma('vm:entry-point')
void alertCallbackDispatcher() {
  Workmanager().executeTask((task, input) async {
    WidgetsFlutterBinding.ensureInitialized();
    DartPluginRegistrant.ensureInitialized();
    try {
      await initializeDateFormatting('fr_FR');
      await AlertEngine.run();
    } catch (_) {
      // une erreur ne doit pas faire boucler WorkManager : on réessaiera au prochain créneau
    }
    return true;
  });
}

class AlertScheduler {
  static bool _init = false;

  static Future<void> _ensure() async {
    if (!_init) {
      await Workmanager().initialize(alertCallbackDispatcher);
      _init = true;
    }
  }

  /// Lance une vérification en arrière-plan dans ~10 s (on peut fermer l'app).
  static Future<void> runOnceSoon() async {
    await _ensure();
    await Workmanager().registerOneOffTask(
      '$kAlertTask-once',
      kAlertTask,
      initialDelay: const Duration(seconds: 10),
      constraints: Constraints(networkType: NetworkType.connected),
      existingWorkPolicy: ExistingWorkPolicy.replace,
    );
  }

  /// [changed] : réglage modifié → on remplace la planification ; sinon on
  /// garde l'existante (rouvrir l'app ne repousse pas la prochaine vérification).
  static Future<void> apply(int minutes, {bool changed = false}) async {
    try {
      await _ensure();
      if (minutes <= 0) {
        await Workmanager().cancelByUniqueName(kAlertTask);
        return;
      }
      await Workmanager().registerPeriodicTask(
        kAlertTask,
        kAlertTask,
        frequency: Duration(minutes: minutes < 15 ? 15 : minutes),
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: changed ? ExistingPeriodicWorkPolicy.update : ExistingPeriodicWorkPolicy.keep,
        initialDelay: const Duration(minutes: 2),
      );
    } catch (_) {
      // plate-forme sans WorkManager (web, tests) : on ignore
    }
  }
}
