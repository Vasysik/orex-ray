import 'package:flutter/widgets.dart';

/// Above the Navigator so sheets, popups and nested screens share the policy.
/// Only presentation changes. Never use masked text for a link, export or route.
class AddressPrivacy extends InheritedWidget {
  const AddressPrivacy(
      {super.key, required this.enabled, required super.child});

  final bool enabled;

  @override
  bool updateShouldNotify(AddressPrivacy oldWidget) =>
      oldWidget.enabled != enabled;

  // Provider names may contain an IP, a URL or even a complete credential.
  static final _sensitive = RegExp(
    r'@|://|::|(?:[a-fA-F0-9]{1,4}:){3}|(?:\d{1,3}\.){3}\d{1,3}|'
    r'[\p{L}\d_-]{1,63}\.[\p{L}]{2,}|'
    r'[a-fA-F0-9]{8}-(?:[a-fA-F0-9]{4}-){3}[a-fA-F0-9]{12}',
    unicode: true,
  );
}

extension AddressDisplay on BuildContext {
  bool get hideAddresses =>
      dependOnInheritedWidgetOfExactType<AddressPrivacy>()?.enabled ?? false;

  String privateAddress(String value) => hideAddresses ? '••••' : value;

  String privateLabel(String value) =>
      hideAddresses && AddressPrivacy._sensitive.hasMatch(value)
          ? '••••'
          : value;
}
