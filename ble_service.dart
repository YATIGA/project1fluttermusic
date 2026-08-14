import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter_blue_plus/flutter_blue_plus.dart' as fbp;
import 'package:flutter_ble_peripheral/flutter_ble_peripheral.dart' as fbp_peripheral;

class BleService {
  // 24 символа префикса. Оставляем 12 символов под данные.
  static const String UUID_PREFIX = '12345678-1234-1234-1234-'; 
  static const String APP_SIGNATURE = 'abc'; // Сократили до 3 символов для экономии места

  static int currentTrackId = 0;
  static bool _isAdvertisingActive = false;
  
  static final fbp_peripheral.FlutterBlePeripheral _peripheral = fbp_peripheral.FlutterBlePeripheral();
  static final int _deviceId = Random().nextInt(65536); // 2 байта (4 символа в hex)

  // Счетчик, который меняется каждую секунду (1 символ в hex: от 0 до f)
  static int _advertisementCounter = 0;
  static Timer? _counterTimer;

  // Итоговый UUID: 12345678-1234-1234-1234-abcddddttc (где d-device(4), t-track(2), c-counter(1))
  static String _generateDynamicUuid(int trackId) {
    final devHex = _deviceId.toRadixString(16).padLeft(4, '0'); 
    final trackHex = trackId.toRadixString(16).padLeft(2, '0'); 
    final countHex = _advertisementCounter.toRadixString(16); 
    
    // Добиваем нулями до ровного счета в 12 символов для последней группы UUID
    return '$UUID_PREFIX$APP_SIGNATURE$devHex$trackHex$countHex'.padRight(36, '0');
  }

  static fbp_peripheral.AdvertiseData _getAdvertiseData(int trackId) {
    return fbp_peripheral.AdvertiseData(
      localName: 'MusicNear',
      serviceUuid: _generateDynamicUuid(trackId),
      manufacturerId: 0xFFFF, 
      manufacturerData: Uint8List.fromList([(_deviceId >> 8) & 0xFF, _deviceId & 0xFF, trackId]), 
    );
  }

  // Извлекаем Device ID (смотрим на те же индексы, сместив из-за счетчика)
  static int? extractDeviceIdFromUuid(String uuid) {
    final cleanUuid = uuid.toLowerCase().replaceAll('-', '');
    final cleanPrefix = UUID_PREFIX.toLowerCase().replaceAll('-', '');
    
    if (cleanUuid.startsWith('$cleanPrefix$APP_SIGNATURE')) {
      // Вырезаем 4 символа Device ID
      final devHex = cleanUuid.substring(cleanPrefix.length + APP_SIGNATURE.length, cleanPrefix.length + APP_SIGNATURE.length + 4);
      return int.tryParse(devHex, radix: 16);
    }
    return null;
  }

  // Извлекаем Track ID
  static int? extractTrackIdFromUuid(String uuid) {
    final cleanUuid = uuid.toLowerCase().replaceAll('-', '');
    final cleanPrefix = UUID_PREFIX.toLowerCase().replaceAll('-', '');
    
    if (cleanUuid.startsWith('$cleanPrefix$APP_SIGNATURE')) {
      // Вырезаем 2 символа Track ID (идут сразу за Device ID)
      final trackHex = cleanUuid.substring(cleanPrefix.length + APP_SIGNATURE.length + 4, cleanPrefix.length + APP_SIGNATURE.length + 6);
      return int.tryParse(trackHex, radix: 16);
    }
    return null;
  }

  static Future<void> updateTrackId(int trackId) async {
    currentTrackId = trackId;
    if (_isAdvertisingActive) {
      _restartBroadcastSilently();
    }
  }

  // Быстрый перезапуск трансляции без изменения внешнего статуса
  static Future<void> _restartBroadcastSilently() async {
    try {
      await _peripheral.stop();
      await _peripheral.start(advertiseData: _getAdvertiseData(currentTrackId));
    } catch (e) {
      print('BLE Counter Error: $e');
    }
  }

  static Future<void> startBroadcast() async {
    try {
      if (!await _peripheral.isSupported) return;

      await _peripheral.start(advertiseData: _getAdvertiseData(currentTrackId));
      _isAdvertisingActive = true;

      // ЗАПУСКАЕМ ТАЙМЕР: Каждую секунду меняем хвост UUID
      _counterTimer?.cancel();
      _counterTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        _advertisementCounter = (_advertisementCounter + 1) % 16; // крутится от 0 до 15
        if (_isAdvertisingActive) {
          _restartBroadcastSilently();
        }
      });
    } catch (e) {
      _isAdvertisingActive = false;
    }
  }

  static Future<void> stopBroadcast() async {
    try {
      _counterTimer?.cancel();
      await _peripheral.stop();
      _isAdvertisingActive = false;
    } catch (e) {}
  }

  static Stream<List<fbp.ScanResult>> scanForDevices() {
    fbp.FlutterBluePlus.startScan(
      timeout: const Duration(seconds: 10),
      continuousUpdates: true, 
    );

    return fbp.FlutterBluePlus.onScanResults.map((results) {
      return results.where((r) {
        return r.advertisementData.serviceUuids.any((guid) {
          return extractTrackIdFromUuid(guid.toString()) != null;
        });
      }).toList();
    });
  }

  static Future<void> stopScan() async {
    await fbp.FlutterBluePlus.stopScan();
  }
}
