import '../js_bridge_handler_context.dart';

/// Registers JS message handlers for game lifecycle events:
/// run, installed, uninstalled, notifyError.
void registerGameHandlers(JsBridgeHandlerContext ctx) {
  ctx.runtime.onMessage('run', (dynamic message) {
    print('Received run message: $message');
    try {
      final args = ctx.parseArgs(message);
      ctx.callbacks['run']!(args);
    } catch (e) {
      print('Error handling message run: $e');
    }
  });

  ctx.runtime.onMessage('installed', (dynamic message) async {
    try {
      final args = ctx.parseArgs(message);
      print('Received installed message: $args');
      final callback = ctx.callbacks['installed'];
      if (callback != null) await callback(args);
      return 'success';
    } catch (e) {
      print('Error handling installed: $e');
      return 'error:0:$e';
    }
  });

  ctx.runtime.onMessage('uninstalled', (dynamic message) async {
    try {
      final args = ctx.parseArgs(message);
      print('Received uninstalled message: $args');
      final callback = ctx.callbacks['uninstalled'];
      if (callback != null) await callback(args);
      return 'success';
    } catch (e) {
      print('Error handling uninstalled: $e');
      return 'error:0:$e';
    }
  });

  ctx.runtime.onMessage('notifyError', (dynamic message) async {
    try {
      final args = ctx.parseArgs(message);
      print('Received error notification: $args');
      final callback = ctx.callbacks['notifyError'];
      if (callback != null) await callback(args);
      return 'success';
    } catch (e) {
      print('Error handling notifyError: $e');
      return 'error';
    }
  });

  ctx.runtime.onMessage('getOrStartServer', (dynamic message) async {
    try {
      final args = ctx.parseArgs(message);
      print('Received getOrStartServer message: $args');
      final callback = ctx.callbacks['getOrStartServer'];
      if (callback == null) return 'error:0:getOrStartServer callback not registered';
      final result = await callback(args);
      return result?.toString() ?? 'error:0:No result from getOrStartServer';
    } catch (e) {
      print('Error handling getOrStartServer: $e');
      return 'error:0:$e';
    }
  });
}
