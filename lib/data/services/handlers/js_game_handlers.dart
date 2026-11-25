import 'package:crypto/crypto.dart';

import '../js_bridge_handler_context.dart';

/// Registers JS message handlers for game lifecycle events:
/// run, installed, uninstalled, notifyError.
void registerGameHandlers(JsBridgeHandlerContext ctx) {
  ctx.runtime.onMessage('bigInt', (dynamic message) {
    try {
      final args = ctx.parseArgs(message);
      BigInt parseInteger(dynamic value) {
        if (value is! String ||
            !RegExp(r'^(?:[+-]?[0-9]+|0[xX][0-9a-fA-F]+)$').hasMatch(value) ||
            value.length > 20000) {
          throw ArgumentError(
            'Expected an integer string of at most 20000 characters',
          );
        }
        return BigInt.parse(value);
      }

      final left = parseInteger(args['left']);
      final operation = args['operation'];
      if (operation == 'convert') return left.toString();
      if (operation == 'asUintN') {
        final bits = args['bits'];
        if (bits is! int || bits < 0 || bits > 65536) {
          throw ArgumentError('bits must be an integer between 0 and 65536');
        }
        return left.toUnsigned(bits).toString();
      }
      if (operation == 'toString') {
        final radix = args['radix'];
        if (radix is! int || radix < 2 || radix > 36) {
          throw ArgumentError('radix must be an integer between 2 and 36');
        }
        return left.toRadixString(radix);
      }
      final right = parseInteger(args['right']);
      return switch (operation) {
        'add' => (left + right).toString(),
        'subtract' => (left - right).toString(),
        'multiply' => (left * right).toString(),
        'divide' => (left ~/ right).toString(),
        'remainder' => left.remainder(right).toString(),
        'and' => (left & right).toString(),
        'or' => (left | right).toString(),
        'xor' => (left ^ right).toString(),
        _ => throw ArgumentError('Unsupported BigInt operation: $operation'),
      };
    } catch (error) {
      return 'error:0:$error';
    }
  });

  ctx.runtime.onMessage('sha1Hex', (dynamic message) {
    try {
      final hex = ctx.parseArgs(message)['hex'];
      if (hex is! String || !RegExp(r'^(?:[0-9a-fA-F]{2})*$').hasMatch(hex)) {
        throw ArgumentError('hex must be an even-length hexadecimal string');
      }
      final bytes = [
        for (var offset = 0; offset < hex.length; offset += 2)
          int.parse(hex.substring(offset, offset + 2), radix: 16),
      ];
      return sha1.convert(bytes).toString();
    } catch (error) {
      return 'error:0:$error';
    }
  });

  ctx.runtime.onMessage('signBytes', (dynamic message) {
    try {
      final args = ctx.parseArgs(message);
      final algorithm = args['algorithm'];
      if (algorithm is! String || algorithm.toUpperCase() != 'HMAC-SHA1') {
        throw ArgumentError('Unsupported signing algorithm: $algorithm');
      }

      List<int> decodeHex(dynamic value, String name) {
        if (value is! String ||
            !RegExp(r'^(?:[0-9a-fA-F]{2})*$').hasMatch(value)) {
          throw ArgumentError(
            '$name must be an even-length hexadecimal string',
          );
        }
        return [
          for (var offset = 0; offset < value.length; offset += 2)
            int.parse(value.substring(offset, offset + 2), radix: 16),
        ];
      }

      final key = decodeHex(args['keyHex'], 'keyHex');
      final bytes = decodeHex(args['hex'], 'hex');
      return Hmac(sha1, key).convert(bytes).toString();
    } catch (error) {
      return 'error:0:$error';
    }
  });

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
      if (callback == null)
        return 'error:0:getOrStartServer callback not registered';
      final result = await callback(args);
      return result?.toString() ?? 'error:0:No result from getOrStartServer';
    } catch (e) {
      print('Error handling getOrStartServer: $e');
      return 'error:0:$e';
    }
  });
}
