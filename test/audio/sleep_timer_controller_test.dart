import 'package:flutter_test/flutter_test.dart';
import 'package:speakify/audio/sleep_timer_controller.dart';

void main() {
  group('SleepTimerController', () {
    test('fires onExpired when countdown completes', () async {
      var expiredCount = 0;
      final controller = SleepTimerController(
        onExpired: () async {
          expiredCount++;
        },
      );

      controller.startCountdown(const Duration(seconds: 2));
      expect(controller.currentState.isActive, isTrue);
      expect(controller.currentState.stopAtEndOfPage, isFalse);

      await Future<void>.delayed(const Duration(milliseconds: 2400));

      expect(expiredCount, 1);
      expect(controller.currentState.isActive, isFalse);
      await controller.dispose();
    });

    test('end-of-page mode consumes once and then clears', () async {
      final controller = SleepTimerController(onExpired: () async {});

      controller.setStopAtEndOfPage();
      expect(controller.currentState.isActive, isTrue);
      expect(controller.currentState.badgeLabel, 'Page');

      expect(controller.consumeEndOfPageStopIfActive(), isTrue);
      expect(controller.currentState.isActive, isFalse);
      expect(controller.consumeEndOfPageStopIfActive(), isFalse);

      await controller.dispose();
    });

    test('cancel stops active countdown without firing onExpired', () async {
      var expiredCount = 0;
      final controller = SleepTimerController(
        onExpired: () async {
          expiredCount++;
        },
      );

      controller.startCountdown(const Duration(seconds: 2));
      controller.cancel();
      expect(controller.currentState.isActive, isFalse);

      await Future<void>.delayed(const Duration(milliseconds: 2200));
      expect(expiredCount, 0);
      await controller.dispose();
    });
  });
}
