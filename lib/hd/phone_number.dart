/// Turns a WhatsApp number as people actually type it into the E.164 form
/// the backend requires ("Use international format, e.g. +2348012345678").
library;

/// Calling codes for regions we're likely to see, keyed by ISO country
/// (the phone's locale region). Used only to complete a local number.
const kCallingCodes = <String, String>{
  'NG': '234',
  'GH': '233',
  'KE': '254',
  'ZA': '27',
  'UG': '256',
  'TZ': '255',
  'CM': '237',
  'SN': '221',
  'CI': '225',
  'EG': '20',
  'GB': '44',
  'US': '1',
  'CA': '1',
  'IN': '91',
  'AE': '971',
};

/// Returns `+<digits>`, or null when the number can't be made valid.
///
///  - "+234 803 123 4567", "00234 803…" → "+2348031234567"
///  - "2348031234567" (country code, no plus) → "+2348031234567"
///  - "0803 123 4567" (local, trunk 0) → "+2348031234567" given [region] NG
///  - a local number with no known [region] → null (we can't guess)
String? toE164(String raw, {String? region}) {
  final trimmed = raw.trim();
  var digits = trimmed.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isEmpty) return null;

  final callingCode = region == null ? null : kCallingCodes[region.toUpperCase()];

  if (trimmed.startsWith('+')) {
    // Already international.
  } else if (digits.startsWith('00')) {
    digits = digits.substring(2);
  } else if (digits.startsWith('0')) {
    if (callingCode == null) return null;
    digits = '$callingCode${digits.substring(1)}';
  } else if (callingCode != null && !digits.startsWith(callingCode) && digits.length <= 10) {
    // e.g. "8031234567": a national number typed without the trunk 0.
    digits = '$callingCode$digits';
  }

  // E.164 allows at most 15 digits; anything under 8 isn't a real number.
  if (digits.length < 8 || digits.length > 15 || digits.startsWith('0')) return null;
  return '+$digits';
}
