import 'package:sip_ua/sip_ua.dart';

class SipSharedHelperService {
  SipSharedHelperService._();

  static final SipSharedHelperService instance = SipSharedHelperService._();

  final SIPUAHelper helper = SIPUAHelper();
}
