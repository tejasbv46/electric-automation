import 'package:flutter/material.dart';
import '../models/home_models.dart';

IconData deviceIcon(DeviceType type) {
  switch (type) {
    case DeviceType.light:
      return Icons.lightbulb_outline_rounded;
    case DeviceType.plug:
      return Icons.power_outlined;
    case DeviceType.ac:
      return Icons.ac_unit_rounded;
    case DeviceType.fan:
      return Icons.toys_outlined;
    case DeviceType.fridge:
      return Icons.kitchen_outlined;
    case DeviceType.appliance:
      return Icons.coffee_maker_outlined;
    case DeviceType.sensor:
      return Icons.sensors_rounded;
    case DeviceType.tv:
      return Icons.tv_rounded;
    case DeviceType.lock:
      return Icons.lock_outline_rounded;
    case DeviceType.vacuum:
      return Icons.cleaning_services_outlined;
    case DeviceType.sprinkler:
      return Icons.water_drop_outlined;
    case DeviceType.speaker:
      return Icons.speaker_outlined;
    case DeviceType.hub:
      return Icons.hub_outlined;
    case DeviceType.wpt:
      return Icons.wifi_tethering_rounded;
  }
}
