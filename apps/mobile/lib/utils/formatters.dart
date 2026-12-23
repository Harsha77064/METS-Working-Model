// Small text-formatting helpers shared by many screens.
// (No extra package needed. Later you could switch to the `intl` package.)

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

const _fullMonths = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// 2026-11-01 -> "November 2026"
String formatMonth(DateTime d) => '${_fullMonths[d.month - 1]} ${d.year}';

/// 2026-11-30 -> "MON"
String formatWeekday(DateTime d) => _weekdays[d.weekday - 1].toUpperCase();

/// 9 hours 2 minutes -> "9h 02m"
String formatDuration(Duration d) =>
    '${d.inHours}h ${(d.inMinutes % 60).toString().padLeft(2, '0')}m';

/// 2026-12-02 -> "Wed, 2 Dec"
String formatShortDate(DateTime d) =>
    '${_weekdays[d.weekday - 1]}, ${d.day} ${_months[d.month - 1]}';

/// 09:05 -> "9:05 AM"
String formatTime(DateTime d) {
  final hour12 = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final minute = d.minute.toString().padLeft(2, '0');
  return '$hour12:$minute ${d.hour < 12 ? 'AM' : 'PM'}';
}

/// 18400 -> "₹18,400", 1250000 -> "₹12,50,000" (Indian digit grouping)
String formatRupees(int amount) {
  final digits = amount.toString();
  if (digits.length <= 3) return '₹$digits';
  final last3 = digits.substring(digits.length - 3);
  var rest = digits.substring(0, digits.length - 3);
  final groups = <String>[];
  while (rest.length > 2) {
    groups.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) groups.insert(0, rest);
  return '₹${groups.join(',')},$last3';
}

/// 310000 -> "₹3.1L", 200000 -> "₹2L" (L = lakh = 1,00,000)
String formatLakh(int amount) {
  final lakhs = (amount / 100000).toStringAsFixed(1);
  return '₹${lakhs.replaceAll('.0', '')}L';
}

/// 2025-03-12 -> "12 Mar 2025"
String formatDate(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

/// 2026-12-01 -> "1 Dec"
String formatDayMonth(DateTime d) => '${d.day} ${_months[d.month - 1]}';

/// 570 minutes after midnight -> "9:30 AM"
String formatMinutes(int minutes) =>
    formatTime(DateTime(2000, 1, 1, minutes ~/ 60, minutes % 60));

/// When something happened, as the visit screens show it:
/// today -> "Today 11:05 AM"; another day -> "Tue 1 Dec", or
/// "Tue 1 Dec 5:10 PM" when [withTime] is true.
String formatWhen(DateTime t, {bool withTime = false, DateTime? now}) {
  final today = now ?? DateTime.now();
  if (t.year == today.year && t.month == today.month && t.day == today.day) {
    return 'Today ${formatTime(t)}';
  }
  final day = '${_weekdays[t.weekday - 1]} ${formatDayMonth(t)}';
  return withTime ? '$day ${formatTime(t)}' : day;
}
