import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Premium theme lock: upar wali patti dark navy, neeche safed navigation bar
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Color(0xFF17245C),
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.white,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );
  runApp(const SmartSchoolApp());
}

const String kRole = String.fromEnvironment('ROLE', defaultValue: 'principal');

class SmartSchoolApp extends StatelessWidget {
  const SmartSchoolApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Smart School',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF4F46E5),
          primary: const Color(0xFF4F46E5),
        ),
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFFEEF1FF),
      ),
      home: const RoleHome(),
    );
  }
}

class RoleHome extends StatelessWidget {
  const RoleHome({super.key});

  @override
  Widget build(BuildContext context) {
    switch (kRole) {
      case 'teacher':
        return const TeacherPage();
      case 'student':
        return const StudentPage();
      default:
        return const PrincipalPage();
    }
  }
}

/* ==================== DATA ==================== */

class StudentRecord {
  final String name;
  final String cls;
  final int roll;
  final int age;
  final String father;
  final int attPct;
  bool feesPaid;
  String today;
  StudentRecord({
    required this.name,
    required this.cls,
    required this.roll,
    required this.age,
    required this.father,
    required this.attPct,
    required this.feesPaid,
    required this.today,
  });
}

class NoticeItem {
  final String type; // general | holiday | fees
  final String title;
  final String msg;
  final String lang;
  final String from;
  NoticeItem({
    required this.type,
    required this.title,
    required this.msg,
    required this.lang,
    required this.from,
  });
}

class ApprovalItem {
  final int id;
  final String kind; // teacher-att | teacher-reg | student-reg
  final String title;
  final String desc;
  final String? newName;
  final String? newCls;
  final String? backendId; // backend row id (live approval ke liye)
  String status; // Pending | Approved | Rejected
  ApprovalItem({
    required this.id,
    required this.kind,
    required this.title,
    required this.desc,
    this.newName,
    this.newCls,
    this.backendId,
    this.status = 'Pending',
  });
}

class HomeworkItem {
  final String sub;
  final String text;
  final String cls;
  HomeworkItem({required this.sub, required this.text, required this.cls});
}

/* ==================== SCHOOL STRUCTURE ====================
   Principal school registration karke ye structure banata hai.
   Live version me yehi structure Teacher/Student app me sync hoga. */
class SchoolStructure {
  final String schoolName;
  final String principalName;
  final String mobile;
  final int fromClass;
  final int toClass;
  final List<String> sections;
  final List<String> mediums; // Hindi / English

  const SchoolStructure({
    required this.schoolName,
    required this.principalName,
    required this.mobile,
    required this.fromClass,
    required this.toClass,
    required this.sections,
    required this.mediums,
  });

  List<String> get classrooms {
    final list = <String>[];
    for (var c = fromClass; c <= toClass; c++) {
      for (final s in sections) {
        for (final m in mediums) {
          list.add('Class $c-$s ($m Medium)');
        }
      }
    }
    return list;
  }

  int get classroomCount =>
      (toClass - fromClass + 1) * sections.length * mediums.length;

  Map<String, dynamic> toJson() => {
    'schoolName': schoolName,
    'principalName': principalName,
    'mobile': mobile,
    'fromClass': fromClass,
    'toClass': toClass,
    'sections': sections,
    'mediums': mediums,
  };

  factory SchoolStructure.fromJson(Map<String, dynamic> j) {
    List<String> strList(dynamic v, List<String> fallback) {
      if (v is List && v.isNotEmpty) {
        return v.map((e) => e.toString()).toList();
      }
      return fallback;
    }

    return SchoolStructure(
      schoolName: (j['schoolName'] ?? 'Smart School').toString(),
      principalName: (j['principalName'] ?? '').toString(),
      mobile: (j['mobile'] ?? '').toString(),
      fromClass: (j['fromClass'] is int) ? j['fromClass'] as int : 6,
      toClass: (j['toClass'] is int) ? j['toClass'] as int : 10,
      sections: strList(j['sections'], ['A', 'B']),
      mediums: strList(j['mediums'], ['Hindi', 'English']),
    );
  }
}

const SchoolStructure kDefaultStructure = SchoolStructure(
  schoolName: 'Smart School',
  principalName: 'Ramesh Gupta',
  mobile: '9876543210',
  fromClass: 6,
  toClass: 10,
  sections: ['A', 'B'],
  mediums: ['Hindi', 'English'],
);

/* ==================== LIVE BACKEND (Supabase) ====================
   Publishable key public-safe hoti hai. Backend band ho to app
   offline fallback hai, crash nahi hota. */
const String kSupabaseUrl = 'https://sxeajlndhyvyxcbizrxn.supabase.co';
const String kSupabaseKey = 'sb_publishable_VjFiQkeRBYqJAW3FHVypTg_yWp4dX68';
// Groq AI (free key user ne di hai). Launch se pehle isey backend proxy ke peeche chhupana hoga.
const String kGroqKey = String.fromEnvironment('GROQ_KEY', defaultValue: '');
const String kGroqModel = 'openai/gpt-oss-20b';

List<String> strListOf(dynamic v, List<String> fallback) {
  if (v is List && v.isNotEmpty) return v.map((e) => e.toString()).toList();
  return fallback;
}

Future<List<Map<String, dynamic>>> ssFetch(
  String table, [
  Map<String, String> params = const {},
]) async {
  // Mobile network kabhi dheema hota hai — 2 baar try karo
  for (var attempt = 0; attempt < 2; attempt++) {
    try {
      final uri = Uri.parse('$kSupabaseUrl/rest/v1/$table')
          .replace(queryParameters: params.isEmpty ? null : params);
      final r = await http
          .get(
            uri,
            headers: {
              'apikey': kSupabaseKey,
              'Authorization': 'Bearer $kSupabaseKey',
            },
          )
          .timeout(const Duration(seconds: 12));
      if (r.statusCode == 200) {
        final decoded = jsonDecode(r.body);
        if (decoded is List) {
          return decoded.whereType<Map<String, dynamic>>().toList();
        }
      }
    } catch (_) {
      // backend band/offline — dusri baar try karo, fir khaali list
    }
  }
  return [];
}

Future<bool> ssInsert(String table, Map<String, dynamic> body) async {
  try {
    final r = await http
        .post(
          Uri.parse('$kSupabaseUrl/rest/v1/$table'),
          headers: {
            'apikey': kSupabaseKey,
            'Authorization': 'Bearer $kSupabaseKey',
            'Content-Type': 'application/json',
            'Prefer': 'return=minimal',
          },
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 8));
    return r.statusCode < 300;
  } catch (_) {
    return false;
  }
}

Future<bool> ssPatch(
  String table,
  Map<String, String> filter,
  Map<String, dynamic> body,
) async {
  try {
    final uri = Uri.parse('$kSupabaseUrl/rest/v1/$table')
        .replace(queryParameters: filter);
    final r = await http
        .patch(
          uri,
          headers: {
            'apikey': kSupabaseKey,
            'Authorization': 'Bearer $kSupabaseKey',
            'Content-Type': 'application/json',
            'Prefer': 'return=minimal',
          },
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 8));
    return r.statusCode < 300;
  } catch (_) {
    return false;
  }
}

SchoolStructure structureFromRow(Map<String, dynamic> r) {
  return SchoolStructure(
    schoolName: (r['name'] ?? 'Smart School').toString(),
    principalName: (r['principal_name'] ?? '').toString(),
    mobile: (r['mobile'] ?? '').toString(),
    fromClass: r['from_class'] is int ? r['from_class'] as int : 6,
    toClass: r['to_class'] is int ? r['to_class'] as int : 10,
    sections: strListOf(r['sections'], ['A', 'B']),
    mediums: strListOf(r['mediums'], ['Hindi', 'English']),
  );
}

List<NoticeItem> noticesFromRows(List<Map<String, dynamic>> rows) {
  return rows
      .map(
        (r) => NoticeItem(
          type: (r['type'] ?? 'general').toString(),
          title: (r['title'] ?? '').toString(),
          msg: (r['msg'] ?? '').toString(),
          lang: (r['lang'] ?? 'Hinglish').toString(),
          from: (r['from_role'] ?? 'Principal').toString(),
        ),
      )
      .toList();
}

const List<Color> kPalette = [
  Color(0xFF4F46E5),
  Color(0xFF16A34A),
  Color(0xFFF59E0B),
  Color(0xFFDB2777),
  Color(0xFF0891B2),
  Color(0xFF7C3AED),
  Color(0xFFDC2626),
  Color(0xFF0D9488),
];

String initialsOf(String name) {
  final parts = name.trim().split(RegExp(r'\s+'));
  if (parts.isEmpty) return '?';
  if (parts.length == 1) return parts[0].substring(0, 1).toUpperCase();
  return (parts[0][0] + parts[1][0]).toUpperCase();
}

/* ==================== SMALL WIDGETS ==================== */

class FadeSlide extends StatelessWidget {
  final Widget child;
  final int delayMs;
  const FadeSlide({super.key, required this.child, this.delayMs = 0});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 480 + delayMs),
      curve: Curves.easeOut,
      builder: (context, t, child) {
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, (1 - t) * 22),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

class CountUp extends StatelessWidget {
  final int value;
  final String suffix;
  final TextStyle? style;
  const CountUp({super.key, required this.value, this.suffix = '', this.style});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<int>(
      tween: IntTween(begin: 0, end: value),
      duration: const Duration(milliseconds: 850),
      curve: Curves.easeOut,
      builder: (context, v, _) => Text('$v$suffix', style: style),
    );
  }
}

class LiveDot extends StatefulWidget {
  const LiveDot({super.key});

  @override
  State<LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<LiveDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 850),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(
      scale: Tween<double>(begin: 0.75, end: 1.2).animate(_c),
      child: Container(
        width: 9,
        height: 9,
        decoration: const BoxDecoration(
          color: Color(0xFF22C55E),
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

class TypingDots extends StatefulWidget {
  const TypingDots({super.key});

  @override
  State<TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat();

  double _pulse(double phase) {
    final p = phase % 1.0;
    return 0.55 + 0.65 * (1 - ((p - 0.5).abs() * 2));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (c, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(3, (i) {
            return Padding(
              padding: EdgeInsets.only(right: i == 2 ? 0 : 5),
              child: Transform.scale(
                scale: _pulse(_c.value * 1.6 - i * 0.22),
                child: Container(
                  width: 9,
                  height: 9,
                  decoration: const BoxDecoration(
                    color: Color(0xFF4F46E5),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            );
          }),
        );
      },
    );
  }
}

class AppHeader extends StatelessWidget {
  final String roleLine;
  const AppHeader({super.key, required this.roleLine});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0B1440), Color(0xFF2B3AA8), Color(0xFF6D28D9)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(28),
        boxShadow: const [
          BoxShadow(
            color: Color(0x55141E64),
            blurRadius: 24,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFFFBBF24), Color(0xFFF97316)],
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            alignment: Alignment.center,
            child: const Text(
              'S',
              style: TextStyle(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Flexible(
                      child: Text(
                        'Smart School',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFFF59E0B), Color(0xFFF97316)],
                        ),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: const Text(
                        'PREMIUM',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  roleLine,
                  style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class StatCard extends StatelessWidget {
  final int value;
  final String suffix;
  final String label;
  final Color color;
  const StatCard({
    super.key,
    required this.value,
    this.suffix = '',
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: const [
          BoxShadow(
            color: Color(0x140F172A),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            height: 5,
            width: 42,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          const SizedBox(height: 10),
          CountUp(
            value: value,
            suffix: suffix,
            style: TextStyle(
              fontSize: 27,
              fontWeight: FontWeight.w900,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFF64748B),
            ),
          ),
        ],
      ),
    );
  }
}

Widget noticeTile(NoticeItem n) {
  Color border = const Color(0xFF4F46E5);
  Color bg = const Color(0xFFF8FAFF);
  String tag = 'ANNOUNCEMENT';
  Color tagBg = const Color(0xFFE0E7FF);
  Color tagFg = const Color(0xFF3730A3);
  if (n.type == 'holiday') {
    border = const Color(0xFF16A34A);
    bg = const Color(0xFFF0FDF4);
    tag = 'HOLIDAY';
    tagBg = const Color(0xFFDCFCE7);
    tagFg = const Color(0xFF166534);
  } else if (n.type == 'fees') {
    border = const Color(0xFFF59E0B);
    bg = const Color(0xFFFFFBEB);
    tag = 'FEES';
    tagBg = const Color(0xFFFEF3C7);
    tagFg = const Color(0xFF92400E);
  }
  return Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(18),
      border: Border(left: BorderSide(color: border, width: 5)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: tagBg,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                tag,
                style: TextStyle(
                  color: tagFg,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                n.lang,
                style: const TextStyle(
                  color: Color(0xFF4F46E5),
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 7),
        Text(
          n.title,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 3),
        Text(
          n.msg,
          style: const TextStyle(
            fontSize: 13.5,
            color: Color(0xFF334155),
            height: 1.45,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Bhejnewala: ${n.from}',
          style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
        ),
      ],
    ),
  );
}

void showSnack(BuildContext context, String msg) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(msg),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );
}

Future<void> showSuccessDialog(BuildContext context, String msg) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.4, end: 1),
            duration: const Duration(milliseconds: 450),
            curve: Curves.elasticOut,
            builder: (c, t, _) => Transform.scale(
              scale: t,
              child: const Icon(
                Icons.check_circle,
                color: Color(0xFF16A34A),
                size: 78,
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            msg,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Theek hai'),
          ),
        ],
      ),
    ),
  );
}

InputDecoration fieldDeco(String hint) => InputDecoration(
  hintText: hint,
  filled: true,
  fillColor: const Color(0xFFF8FAFC),
  border: OutlineInputBorder(
    borderRadius: BorderRadius.circular(16),
    borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
  ),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(16),
    borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
  ),
  focusedBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(16),
    borderSide: const BorderSide(color: Color(0xFF4F46E5), width: 2),
  ),
);

Widget dropdownField(
  String value,
  List<String> items,
  ValueChanged<String> onChanged,
) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 12),
    decoration: BoxDecoration(
      color: const Color(0xFFF8FAFC),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xFFE2E8F0)),
    ),
    child: DropdownButton<String>(
      value: value,
      isExpanded: true,
      underline: const SizedBox.shrink(),
      items: items
          .map((s) => DropdownMenuItem(value: s, child: Text(s)))
          .toList(),
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    ),
  );
}

Widget sectionCard({
  required String title,
  String? sub,
  required Widget child,
}) {
  return Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    margin: const EdgeInsets.only(bottom: 12),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(24),
      boxShadow: const [
        BoxShadow(
          color: Color(0x140F172A),
          blurRadius: 18,
          offset: Offset(0, 6),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 16.5,
            fontWeight: FontWeight.w900,
            color: Color(0xFF17245C),
          ),
        ),
        if (sub != null) ...[
          const SizedBox(height: 4),
          Text(
            sub,
            style: const TextStyle(
              fontSize: 12.5,
              color: Color(0xFF64748B),
              height: 1.45,
            ),
          ),
        ],
        const SizedBox(height: 12),
        child,
      ],
    ),
  );
}

/* ==================== PRINCIPAL ==================== */

class PrincipalPage extends StatefulWidget {
  const PrincipalPage({super.key});

  @override
  State<PrincipalPage> createState() => _PrincipalPageState();
}

class _PrincipalPageState extends State<PrincipalPage> {
  final List<StudentRecord> _students = [];
  final List<NoticeItem> _notices = [];
  final List<ApprovalItem> _approvals = [];
  String _feeFilter = 'All';
  String _nType = 'general';
  String _nLang = 'Hinglish';
  final _nTitle = TextEditingController();
  final _nMsg = TextEditingController();

  // ---- School Registration (Principal app se hota hai) ----
  SchoolStructure _structure = kDefaultStructure;
  bool _registered = false;
  bool _editingReg = true;
  int? _livePresentCount;
  int? _liveTeachersPresent;
  int _liveTeacherCount = 0;
  final _schoolNameCtrl = TextEditingController();
  final _principalNameCtrl = TextEditingController();
  final _mobileCtrl = TextEditingController();
  final _sectionsCtrl = TextEditingController();
  String _fromClass = '1';
  String _toClass = '12';
  final Set<String> _regMediums = {};
  // ---- Student Admission (asli data live backend me) ----
  final _admNameCtrl = TextEditingController();
  final _admRollCtrl = TextEditingController();
  String _admClassroom = '';
  bool _admFeesPaid = false;

  @override
  void initState() {
    super.initState();
    _loadRegistration();
    _loadLiveSchool();
    _loadLiveNotices();
    _loadLiveAttendance();
    _loadLiveStudents();
    _loadLiveApprovals();
  }

  Future<void> _loadLiveStudents() async {
    final rows = await ssFetch('ss_students', {
      'select': '*',
      'order': 'created_at.asc',
      'limit': '500',
    });
    if (!mounted) return;
    setState(() {
      _students
        ..clear()
        ..addAll(
          rows.map(
            (r) => StudentRecord(
              name: (r['name'] ?? '').toString(),
              cls: (r['classroom'] ?? '').toString(),
              roll: r['roll'] is int ? r['roll'] as int : 0,
              age: 0,
              father: '',
              attPct: r['att_pct'] is int ? r['att_pct'] as int : 0,
              feesPaid: r['fees_paid'] == true,
              today: 'Present',
            ),
          ),
        );
    });
  }

  Future<void> _loadLiveApprovals() async {
    final items = <ApprovalItem>[];
    var nextId = 100;
    final teachers = await ssFetch('ss_teachers', {
      'select': '*',
      'order': 'created_at.desc',
      'limit': '50',
    });
    var activeCount = 0;
    for (final r in teachers) {
      final status = (r['status'] ?? '').toString();
      if (status == 'active') activeCount++;
      if (status == 'pending') {
        final subjects = strListOf(r['subjects'], const []);
        final classes = strListOf(r['classes'], const []);
        items.add(
          ApprovalItem(
            id: nextId++,
            kind: 'teacher-reg',
            title: '${r['name'] ?? 'Teacher'} — naya Teacher',
            desc:
                '${subjects.join(', ')} • ${r['medium'] ?? ''} Medium • ${classes.length} classes padhayega',
            backendId: (r['id'] ?? '').toString(),
          ),
        );
      }
    }
    if (mounted) setState(() => _liveTeacherCount = activeCount);
    final markers = await ssFetch('ss_attendance', {
      'select': '*',
      'classroom': 'eq.__teacher_attendance__',
      'status': 'eq.Pending',
      'order': 'created_at.desc',
      'limit': '20',
    });
    for (final r in markers) {
      items.add(
        ApprovalItem(
          id: nextId++,
          kind: 'teacher-att-live',
          title: '${r['student_name'] ?? 'Teacher'} ki attendance',
          desc: 'Teacher aaj school aaye hain — approval baki hai',
          backendId: (r['id'] ?? '').toString(),
        ),
      );
    }
    if (!mounted) return;
    setState(() {
      _approvals
        ..clear()
        ..addAll(items);
    });
  }

  Future<void> _admitStudent() async {
    final name = _admNameCtrl.text.trim();
    if (name.isEmpty) {
      showSnack(context, 'Student ka naam likho pehle');
      return;
    }
    final classrooms = _structure.classrooms;
    if (!_registered || classrooms.isEmpty) {
      showSnack(
        context,
        'Pehle School Registration karo, fir student add karo',
      );
      return;
    }
    final classroom =
        _admClassroom.isNotEmpty && classrooms.contains(_admClassroom)
        ? _admClassroom
        : classrooms.first;
    final roll =
        int.tryParse(_admRollCtrl.text.trim()) ??
        (_students.where((s) => s.cls == classroom).length + 1);
    final ok = await ssInsert('ss_students', {
      'name': name,
      'classroom': classroom,
      'roll': roll,
      'fees_paid': _admFeesPaid,
      'att_pct': 0,
    });
    if (!mounted) return;
    if (!ok) {
      showSnack(
        context,
        'Backend me save nahi hua. Internet/backend check karo aur dobara try karo',
      );
      return;
    }
    setState(() {
      _students.add(
        StudentRecord(
          name: name,
          cls: classroom,
          roll: roll,
          age: 0,
          father: '',
          attPct: 0,
          feesPaid: _admFeesPaid,
          today: 'Present',
        ),
      );
      _admNameCtrl.clear();
      _admRollCtrl.clear();
      _admFeesPaid = false;
    });
    await showSuccessDialog(context, '$name ka admission ho gaya!\n$classroom');
  }

  Future<void> _loadLiveSchool() async {
    final rows = await ssFetch('ss_schools', {
      'select': '*',
      'order': 'created_at.desc',
      'limit': '1',
    });
    if (rows.isEmpty || !mounted) return;
    final s = structureFromRow(rows.first);
    setState(() {
      _structure = s;
      _registered = true;
      _editingReg = false;
      _schoolNameCtrl.text = s.schoolName;
      _principalNameCtrl.text = s.principalName;
      _mobileCtrl.text = s.mobile;
      _sectionsCtrl.text = s.sections.join(', ');
      _fromClass = s.fromClass.toString();
      _toClass = s.toClass.toString();
      _regMediums
        ..clear()
        ..addAll(s.mediums);
    });
  }

  Future<void> _loadLiveNotices() async {
    final rows = await ssFetch('ss_notices', {
      'select': '*',
      'order': 'created_at.desc',
      'limit': '10',
    });
    if (rows.isEmpty || !mounted) return;
    setState(
      () => _notices
        ..clear()
        ..addAll(noticesFromRows(rows)),
    );
  }

  Future<void> _loadLiveAttendance() async {
    final now = DateTime.now();
    final today =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final rows = await ssFetch('ss_attendance', {
      'select': '*',
      'att_date': 'eq.$today',
      'limit': '200',
    });
    if (!mounted) return;
    final latest = <String, String>{};
    final teacherNames = <String>{};
    for (final r in rows) {
      final classroom = (r['classroom'] ?? '').toString();
      final status = (r['status'] ?? '').toString();
      final markedBy = (r['marked_by'] ?? '').toString();
      if (classroom == '__teacher_attendance__') {
        if (status == 'Approved') {
          teacherNames.add((r['student_name'] ?? '').toString());
        }
        continue;
      }
      if (markedBy.isNotEmpty) teacherNames.add(markedBy);
      final key = '$classroom|${r['student_name']}';
      latest.putIfAbsent(key, () => status);
    }
    final count = latest.values.where((v) => v == 'Present').length;
    setState(() {
      _livePresentCount = count;
      _liveTeachersPresent = teacherNames.length;
    });
  }

  Future<void> _loadRegistration() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('school_registration_v2');
    if (raw != null) {
      try {
        final m = jsonDecode(raw) as Map<String, dynamic>;
        final s = SchoolStructure.fromJson(m);
        if (!mounted) return;
        setState(() {
          _structure = s;
          _registered = true;
          _editingReg = false;
          _schoolNameCtrl.text = s.schoolName;
          _principalNameCtrl.text = s.principalName;
          _mobileCtrl.text = s.mobile;
          _sectionsCtrl.text = s.sections.join(', ');
          _fromClass = s.fromClass.toString();
          _toClass = s.toClass.toString();
          _regMediums
            ..clear()
            ..addAll(s.mediums);
        });
      } catch (_) {
        // purana local data ignore karo
      }
    }
  }

  Future<void> _saveRegistration() async {
    final name = _schoolNameCtrl.text.trim();
    final fromC = int.tryParse(_fromClass) ?? 6;
    final toC = int.tryParse(_toClass) ?? 10;
    final sections = _sectionsCtrl.text
        .split(',')
        .map((e) => e.trim().toUpperCase())
        .where((e) => e.isNotEmpty)
        .toList();
    if (name.isEmpty) {
      showSnack(context, 'School ka naam likho pehle');
      return;
    }
    if (fromC > toC) {
      showSnack(
        context,
        'Galat hai — FROM class, TO class se badi nahi ho sakti',
      );
      return;
    }
    if (sections.isEmpty) {
      showSnack(context, 'Kam se kam 1 section likho, jaise A, B');
      return;
    }
    if (_regMediums.isEmpty) {
      showSnack(context, 'Kam se kam 1 medium chuno (Hindi ya English)');
      return;
    }
    final structure = SchoolStructure(
      schoolName: name,
      principalName: _principalNameCtrl.text.trim(),
      mobile: _mobileCtrl.text.trim(),
      fromClass: fromC,
      toClass: toC,
      sections: sections,
      mediums: _regMediums.toList(),
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'school_registration_v2',
      jsonEncode(structure.toJson()),
    );
    // Live: registration backend me bhejo, sab apps wahan se padhenge
    unawaited(
      ssInsert('ss_schools', {
        'name': structure.schoolName,
        'principal_name': structure.principalName,
        'mobile': structure.mobile,
        'from_class': structure.fromClass,
        'to_class': structure.toClass,
        'sections': structure.sections,
        'mediums': structure.mediums,
      }),
    );
    if (!mounted) return;
    setState(() {
      _structure = structure;
      _registered = true;
      _editingReg = false;
    });
    await showSuccessDialog(
      context,
      'School register ho gaya!\n${structure.classroomCount} classrooms ban gaye.',
    );
  }

  Widget _infoChip(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(999),
        boxShadow: const [
          BoxShadow(
            color: Color(0x140F172A),
            blurRadius: 8,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          color: Color(0xFF17245C),
        ),
      ),
    );
  }

  Widget _registrationCard() {
    if (_registered && !_editingReg) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF17245C), Color(0xFF4F46E5), Color(0xFF7C3AED)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(26),
          boxShadow: const [
            BoxShadow(
              color: Color(0x55141E64),
              blurRadius: 22,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text(
                  'SCHOOL REGISTERED',
                  style: TextStyle(
                    color: Color(0xFFFBBF24),
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.5,
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => setState(() => _editingReg = true),
                  child: const Text(
                    'Edit',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            Text(
              _structure.schoolName,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              'Principal: ${_structure.principalName}  •  ${_structure.mobile}',
              style: const TextStyle(color: Colors.white70, fontSize: 12.5),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                _infoChip(
                  'Class ${_structure.fromClass} se ${_structure.toClass} tak',
                ),
                _infoChip('Sections: ${_structure.sections.join(', ')}'),
                _infoChip('Medium: ${_structure.mediums.join(', ')}'),
                _infoChip('${_structure.classroomCount} Classrooms'),
              ],
            ),
          ],
        ),
      );
    }
    final classNums = List.generate(12, (i) => '${i + 1}');
    return sectionCard(
      title: _registered
          ? 'School Registration — Badlo'
          : 'School Registration',
      sub: 'Pehle apna school register karo. Class range aur sections yahan se bante hain, fir Teacher aur Student app me wahi classrooms dikhenge.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'School ka Naam',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: Color(0xFF17245C),
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _schoolNameCtrl,
            decoration: fieldDeco('e.g. Gyan Deep Vidyalaya'),
          ),
          const SizedBox(height: 12),
          const Text(
            'Principal ka Naam',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: Color(0xFF17245C),
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _principalNameCtrl,
            decoration: fieldDeco('e.g. Ramesh Gupta'),
          ),
          const SizedBox(height: 12),
          const Text(
            'Principal Mobile Number',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: Color(0xFF17245C),
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _mobileCtrl,
            keyboardType: TextInputType.phone,
            decoration: fieldDeco('e.g. 9876543210'),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Class Kahan Se Hai?',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF17245C),
                      ),
                    ),
                    const SizedBox(height: 6),
                    dropdownField(
                      _fromClass,
                      classNums,
                      (v) => setState(() => _fromClass = v),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Kahan Tak Hai?',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF17245C),
                      ),
                    ),
                    const SizedBox(height: 6),
                    dropdownField(
                      _toClass,
                      classNums,
                      (v) => setState(() => _toClass = v),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            'Kitne Section Hai? (comma se likho)',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: Color(0xFF17245C),
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _sectionsCtrl,
            decoration: fieldDeco('e.g. A, B, C'),
          ),
          const SizedBox(height: 12),
          const Text(
            'Medium (bhasha)',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: Color(0xFF17245C),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: ['Hindi', 'English'].map((m) {
              final sel = _regMediums.contains(m);
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text('$m Medium'),
                  selected: sel,
                  onSelected: (on) => setState(() {
                    if (on) {
                      _regMediums.add(m);
                    } else {
                      _regMediums.remove(m);
                    }
                  }),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFF59E0B),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 15),
              ),
              onPressed: _saveRegistration,
              child: const Text(
                'School Register Karo',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _nTitle.dispose();
    _nMsg.dispose();
    _schoolNameCtrl.dispose();
    _principalNameCtrl.dispose();
    _mobileCtrl.dispose();
    _sectionsCtrl.dispose();
    _admNameCtrl.dispose();
    _admRollCtrl.dispose();
    super.dispose();
  }

  int get _pending => _approvals.where((a) => a.status == 'Pending').length;
  int get _teachersPresent => _liveTeachersPresent ?? 0;

  String _typeLabel(String t) {
    if (t == 'holiday') return 'Holiday / Chhutti';
    if (t == 'fees') return 'Fees Notice';
    return 'General Announcement';
  }

  Future<void> _decide(ApprovalItem a, bool ok) async {
    // Live: pehle backend me decision save karo, fir screen update karo
    if (a.backendId != null && a.backendId!.isNotEmpty) {
      bool saved;
      if (a.kind == 'teacher-reg') {
        saved = await ssPatch(
          'ss_teachers',
          {'id': 'eq.${a.backendId}'},
          {'status': ok ? 'active' : 'rejected'},
        );
      } else {
        saved = await ssPatch(
          'ss_attendance',
          {'id': 'eq.${a.backendId}'},
          {'status': ok ? 'Approved' : 'Rejected'},
        );
      }
      if (!mounted) return;
      if (!saved) {
        showSnack(
          context,
          'Backend me save nahi hua. Internet/backend check karo',
        );
        return;
      }
    }
    if (!mounted) return;
    setState(() => a.status = ok ? 'Approved' : 'Rejected');
    if (ok) {
      await showSuccessDialog(context, '${a.title}\nApprove ho gaya!');
    } else {
      showSnack(context, 'Reject kar diya gaya');
    }
  }

  void _sendNotice() {
    final t = _nTitle.text.trim();
    final m = _nMsg.text.trim();
    if (t.isEmpty || m.isEmpty) {
      showSnack(context, 'Pehle Title aur Message dono likho');
      return;
    }
    setState(() {
      _notices.insert(
        0,
        NoticeItem(
          type: _nType,
          title: t,
          msg: m,
          lang: _nLang,
          from: 'Principal',
        ),
      );
      _nTitle.clear();
      _nMsg.clear();
    });
    unawaited(
      ssInsert('ss_notices', {
        'type': _nType,
        'title': t,
        'msg': m,
        'lang': _nLang,
        'from_role': 'Principal',
      }),
    );
    showSnack(context, 'Notice bhej diya! Sab apps me live dikhega.');
  }

  @override
  Widget build(BuildContext context) {
    final studentsPresent = _livePresentCount ?? 0;
    final unpaid = _students.where((s) => !s.feesPaid).length;
    final filtered = _students.where((s) {
      if (_feeFilter == 'Unpaid') return !s.feesPaid;
      if (_feeFilter == 'Paid') return s.feesPaid;
      return true;
    }).toList();

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const FadeSlide(
                child: AppHeader(roleLine: 'Principal • Director App'),
              ),
              const SizedBox(height: 12),
              FadeSlide(
                delayMs: 80,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF121840),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.campaign, color: Color(0xFFFBBF24), size: 18),
                      SizedBox(width: 8),
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Text(
                            'Kal school band hai (Holiday)  •  Fees ki last date 20 December  •  Class 8B Maths test Friday ko hai',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              FadeSlide(delayMs: 110, child: _registrationCard()),
              FadeSlide(
                delayMs: 140,
                child: GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 1.5,
                  children: [
                    StatCard(
                      value: _teachersPresent,
                      suffix: '',
                      label: 'Teachers present today',
                      color: const Color(0xFF16A34A),
                    ),
                    StatCard(
                      value: studentsPresent,
                      suffix: '/${_students.length}',
                      label: 'Students present today',
                      color: const Color(0xFF4F46E5),
                    ),
                    StatCard(
                      value: unpaid,
                      label: 'Students with fees unpaid',
                      color: const Color(0xFFD97706),
                    ),
                    StatCard(
                      value: _pending,
                      label: 'Approvals pending',
                      color: const Color(0xFF17245C),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              FadeSlide(
                delayMs: 200,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${_students.length} Students • $_liveTeacherCount Teachers',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w900,
                                color: Color(0xFF17245C),
                              ),
                            ),
                            Text(
                              '${_structure.schoolName} • Class ${_structure.fromClass}-${_structure.toClass}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFDCFCE7),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            LiveDot(),
                            SizedBox(width: 6),
                            Text(
                              'LIVE',
                              style: TextStyle(
                                color: Color(0xFF166534),
                                fontSize: 12,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              FadeSlide(
                delayMs: 260,
                child: sectionCard(
                  title: 'Approvals — Approve karo',
                  sub: 'Teacher attendance aur naye admission yahan approve hote hain.',
                  child: _pending == 0
                      ? const Padding(
                          padding: EdgeInsets.symmetric(vertical: 14),
                          child: Center(
                            child: Text(
                              'Koi pending approval nahi hai',
                              style: TextStyle(
                                color: Color(0xFF64748B),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        )
                      : Column(
                          children: _approvals
                              .where((a) => a.status == 'Pending')
                              .map((a) {
                                return Container(
                                  margin: const EdgeInsets.only(bottom: 12),
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF8FAFF),
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                      color: const Color(0xFFE2E8F0),
                                    ),
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      CircleAvatar(
                                        backgroundColor:
                                            kPalette[a.id % kPalette.length],
                                        child: Text(
                                          initialsOf(a.title),
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w900,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              a.title,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w800,
                                                fontSize: 14.5,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              a.desc,
                                              style: const TextStyle(
                                                fontSize: 12.5,
                                                color: Color(0xFF64748B),
                                                height: 1.4,
                                              ),
                                            ),
                                            const SizedBox(height: 10),
                                            Row(
                                              children: [
                                                FilledButton(
                                                  style: FilledButton.styleFrom(
                                                    backgroundColor:
                                                        const Color(0xFF16A34A),
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 16,
                                                          vertical: 8,
                                                        ),
                                                  ),
                                                  onPressed: () =>
                                                      _decide(a, true),
                                                  child: const Text('Approve'),
                                                ),
                                                const SizedBox(width: 8),
                                                OutlinedButton(
                                                  onPressed: () =>
                                                      _decide(a, false),
                                                  child: const Text('Reject'),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              })
                              .toList(),
                        ),
                ),
              ),
              FadeSlide(
                delayMs: 320,
                child: sectionCard(
                  title: 'Notice bhejo sabko',
                  sub: 'Holiday ya Fees ka notice Teacher aur Student dono app me dikhega.',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Notice ka type',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF17245C),
                        ),
                      ),
                      const SizedBox(height: 6),
                      dropdownField(
                        _typeLabel(_nType),
                        [
                          'General Announcement',
                          'Holiday / Chhutti',
                          'Fees Notice',
                        ],
                        (label) {
                          setState(() {
                            if (label.startsWith('Holiday')) {
                              _nType = 'holiday';
                            } else if (label.startsWith('Fees')) {
                              _nType = 'fees';
                            } else {
                              _nType = 'general';
                            }
                          });
                        },
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Notice Title',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF17245C),
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _nTitle,
                        decoration: fieldDeco('e.g. Kal school band hai'),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Message',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF17245C),
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _nMsg,
                        maxLines: 3,
                        decoration: fieldDeco('Poora message likho...'),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Bhasha (Language)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF17245C),
                        ),
                      ),
                      const SizedBox(height: 6),
                      dropdownField(_nLang, const [
                        'English',
                        'Hindi',
                        'Hinglish',
                      ], (v) => setState(() => _nLang = v)),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 15),
                          ),
                          onPressed: _sendNotice,
                          child: const Text(
                            'Notice Bhejo',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (_notices.isEmpty)
                        const Text(
                          'Abhi koi notice nahi hai. Upar se pehla notice bhejo.',
                          style: TextStyle(
                            color: Color(0xFF64748B),
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ..._notices.map(noticeTile),
                    ],
                  ),
                ),
              ),
              FadeSlide(
                delayMs: 350,
                child: sectionCard(
                  title: 'Student Admission — Baccha Add Karo',
                  sub: 'Asli bacche ka naam yahan add karo. Wahi baccha Teacher ki attendance list aur Fees list me live dikhega.',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Student ka Naam',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF17245C),
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _admNameCtrl,
                        decoration: fieldDeco(
                          'Asli bacche ka poora naam likho',
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Class / Section / Medium',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF17245C),
                        ),
                      ),
                      const SizedBox(height: 6),
                      dropdownField(
                        _admClassroom.isNotEmpty &&
                                _structure.classrooms.contains(_admClassroom)
                            ? _admClassroom
                            : (_structure.classrooms.isEmpty
                                  ? ''
                                  : _structure.classrooms.first),
                        _structure.classrooms,
                        (v) => setState(() => _admClassroom = v),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Roll Number (khaali chhodo to auto banega)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF17245C),
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _admRollCtrl,
                        keyboardType: TextInputType.number,
                        decoration: fieldDeco('e.g. 12'),
                      ),
                      SwitchListTile(
                        title: const Text(
                          'Fees pehle se paid hai?',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        value: _admFeesPaid,
                        onChanged: (v) => setState(() => _admFeesPaid = v),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF16A34A),
                            padding: const EdgeInsets.symmetric(vertical: 15),
                          ),
                          onPressed: _admitStudent,
                          child: const Text(
                            'Student Add Karo — Live',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '${_students.length} bacche live system me hain',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF64748B),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              FadeSlide(
                delayMs: 380,
                child: sectionCard(
                  title: 'Fees — Kaun Baki Hai?',
                  sub: 'Filter dabao, unpaid students ki alag list ban jayegi.',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: ['All', 'Unpaid', 'Paid'].map((f) {
                          final selected = _feeFilter == f;
                          Color bg = Colors.white;
                          Color fg = const Color(0xFF64748B);
                          if (selected) {
                            bg = f == 'Unpaid'
                                ? const Color(0xFFDC2626)
                                : const Color(0xFF17245C);
                            fg = Colors.white;
                          }
                          return Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 3,
                              ),
                              child: GestureDetector(
                                onTap: () => setState(() => _feeFilter = f),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 220),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 11,
                                  ),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: bg,
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: selected
                                          ? bg
                                          : const Color(0xFFE2E8F0),
                                    ),
                                  ),
                                  child: Text(
                                    f == 'Unpaid' ? 'Fees Baki' : f,
                                    style: TextStyle(
                                      color: fg,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 12),
                      if (filtered.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 14),
                          child: Center(
                            child: Text(
                              'Is filter me koi baccha nahi hai',
                              style: TextStyle(
                                color: Color(0xFF64748B),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        )
                      else
                        ...filtered.asMap().entries.map((e) {
                          final s = e.value;
                          return Container(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            decoration: const BoxDecoration(
                              border: Border(
                                bottom: BorderSide(color: Color(0xFFF1F5F9)),
                              ),
                            ),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  backgroundColor:
                                      kPalette[e.key % kPalette.length],
                                  child: Text(
                                    initialsOf(s.name),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w900,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 11),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        s.name,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 14.5,
                                        ),
                                      ),
                                      Text(
                                        '${s.cls} • Roll ${s.roll}',
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          color: Color(0xFF64748B),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: s.feesPaid
                                        ? const Color(0xFFDCFCE7)
                                        : const Color(0xFFFEE2E2),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    s.feesPaid ? 'Fees Paid' : 'Fees Baki',
                                    style: TextStyle(
                                      color: s.feesPaid
                                          ? const Color(0xFF166534)
                                          : const Color(0xFF991B1B),
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                    ],
                  ),
                ),
              ),
              FadeSlide(
                delayMs: 440,
                child: sectionCard(
                  title: 'Smart Calendar — December 2026',
                  sub: 'Laal rang = chhutti (Sunday + 25 Dec). Neela = aaj.',
                  child: _decemberCalendar(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _decemberCalendar() {
    const heads = ['Su', 'Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa'];
    return Column(
      children: [
        Row(
          children: heads
              .map(
                (h) => Expanded(
                  child: Center(
                    child: Text(
                      h,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ),
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 8),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            mainAxisSpacing: 5,
            crossAxisSpacing: 5,
            childAspectRatio: 1,
          ),
          itemCount: 35,
          itemBuilder: (context, index) {
            final day = index - 1; // 2 empty cells (Dec 1 = Tuesday)
            if (day < 1 || day > 31) return const SizedBox.shrink();
            final dow = (day + 1) % 7; // 0 = Sunday
            final isOff = dow == 0 || day == 25;
            final isToday = day == 15;
            return TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: Duration(milliseconds: 350 + index * 18),
              curve: Curves.easeOutBack,
              builder: (c, t, child) => Transform.scale(scale: t, child: child),
              child: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isToday
                      ? const Color(0xFF4F46E5)
                      : isOff
                      ? const Color(0xFFFEE2E2)
                      : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Text(
                  '$day',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: isToday
                        ? Colors.white
                        : isOff
                        ? const Color(0xFFDC2626)
                        : const Color(0xFF0F172A),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

/* ==================== TEACHER ==================== */

class TeacherPage extends StatefulWidget {
  const TeacherPage({super.key});

  @override
  State<TeacherPage> createState() => _TeacherPageState();
}

class _TeacherPageState extends State<TeacherPage> {
  // ---- Teacher Profile: Medium + Subjects + Multiple Classes ----
  String _tName = '';
  final _tNameCtrl = TextEditingController();
  String _tMedium = 'Both'; // Hindi | English | Both
  final Set<String> _tSubjects = {};
  final Set<String> _tClasses = {};
  String _selectedClassroom = 'Class 8-B (Hindi Medium)';
  List<StudentRecord> _roster = [];
  bool _profileSaved = false;
  bool _schoolLoaded = false;
  SchoolStructure _liveStructure = kDefaultStructure;

  List<String> get _classOptions =>
      _tClasses.isEmpty ? _liveStructure.classrooms : _tClasses.toList();

  @override
  void initState() {
    super.initState();
    _loadTeacherProfile();
    _loadLiveTeacherData();
  }

  Future<void> _loadLiveTeacherData() async {
    // School structure live se lao (Principal ne jo register kiya)
    final schools = await ssFetch('ss_schools', {
      'select': '*',
      'order': 'created_at.desc',
      'limit': '1',
    });
    if (schools.isNotEmpty && mounted) {
      setState(() {
        _liveStructure = structureFromRow(schools.first);
        _schoolLoaded = true;
        _loadLiveRoster();
      });
    }
    // Teacher profile live se lao
    final teachers = await ssFetch('ss_teachers', {
      'select': '*',
      'order': 'created_at.desc',
      'limit': '20',
    });
    if (teachers.isNotEmpty && mounted) {
      Map<String, dynamic> chosen = teachers.first;
      for (final r in teachers) {
        if ((r['name'] ?? '').toString() == _tName) {
          chosen = r;
          break;
        }
      }
      final classes = strListOf(chosen['classes'], const []);
      final subjects = strListOf(chosen['subjects'], const []);
      setState(() {
        _tName = (chosen['name'] ?? _tName).toString();
        if (_tName.isNotEmpty) _tNameCtrl.text = _tName;
        _tMedium = (chosen['medium'] ?? _tMedium).toString();
        if (subjects.isNotEmpty) {
          _tSubjects
            ..clear()
            ..addAll(subjects);
        }
        if (classes.isNotEmpty) {
          _tClasses
            ..clear()
            ..addAll(classes);
          _profileSaved = true;
          if (!_tClasses.contains(_selectedClassroom)) {
            _selectedClassroom = classes.first;
            _roster = <StudentRecord>[];
            if (_schoolLoaded) _loadLiveRoster();
          }
        }
      });
    }
    // Meri attendance ka live status (Pending/Approved)
    if (_tName.isNotEmpty) {
      final markers = await ssFetch('ss_attendance', {
        'select': '*',
        'classroom': 'eq.__teacher_attendance__',
        'student_name': 'eq.$_tName',
        'order': 'created_at.desc',
        'limit': '1',
      });
      if (markers.isNotEmpty && mounted) {
        final st = (markers.first['status'] ?? '').toString();
        if (st == 'Approved') {
          setState(() => _myAtt = 'Approved');
        } else if (st == 'Pending') {
          setState(() => _myAtt = 'Pending Approval');
        }
      }
    }
    // Notices live se lao
    final notices = await ssFetch('ss_notices', {
      'select': '*',
      'order': 'created_at.desc',
      'limit': '10',
    });
    if (notices.isNotEmpty && mounted) {
      setState(
        () => _notices
          ..clear()
          ..addAll(noticesFromRows(notices)),
      );
    }
  }

  Future<void> _loadTeacherProfile() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('teacher_profile_v2');
    if (raw == null) return;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final classes =
          (m['classes'] as List?)?.map((e) => e.toString()).toList() ??
          <String>[];
      final subjects =
          (m['subjects'] as List?)?.map((e) => e.toString()).toList() ??
          <String>[];
      if (!mounted) return;
      setState(() {
        _tName = (m['name'] ?? _tName).toString();
        if (_tName.isNotEmpty) _tNameCtrl.text = _tName;
        _tMedium = (m['medium'] ?? 'Both').toString();
        _tSubjects
          ..clear()
          ..addAll(subjects);
        _tClasses
          ..clear()
          ..addAll(classes);
        _profileSaved = true;
        if (classes.isNotEmpty) {
          _selectedClassroom = classes.first;
          _roster = <StudentRecord>[];
          if (_schoolLoaded) _loadLiveRoster();
        }
      });
    } catch (_) {
      // purana format ignore, default chalega
    }
  }

  void _selectClassroom(String classroom) {
    setState(() {
      _selectedClassroom = classroom;
      _roster = <StudentRecord>[];
      if (_schoolLoaded) _loadLiveRoster();
    });
  }

  Future<void> _saveTeacherProfile() async {
    final enteredName = _tNameCtrl.text.trim();
    if (enteredName.isEmpty) {
      showSnack(context, 'Pehle apna naam likho');
      return;
    }
    _tName = enteredName;
    if (_tClasses.isEmpty) {
      showSnack(context, 'Kam se kam 1 class chuno jise tum padhaoge');
      return;
    }
    if (_tSubjects.isEmpty) {
      showSnack(context, 'Kam se kam 1 subject chuno');
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'teacher_profile_v2',
      jsonEncode({
        'name': _tName,
        'medium': _tMedium,
        'subjects': _tSubjects.toList(),
        'classes': _tClasses.toList(),
      }),
    );
    unawaited(
      ssInsert('ss_teachers', {
        'name': _tName,
        'subjects': _tSubjects.toList(),
        'medium': _tMedium,
        'classes': _tClasses.toList(),
        'status': 'active',
      }),
    );
    if (!mounted) return;
    setState(() {
      _profileSaved = true;
      if (!_tClasses.contains(_selectedClassroom)) {
        _selectedClassroom = _tClasses.first;
        _roster = <StudentRecord>[];
        if (_schoolLoaded) _loadLiveRoster();
      }
    });
    await showSuccessDialog(
      context,
      'Teacher profile save ho gaya!\nMedium: $_tMedium\nTum ${_tClasses.length} classes padhaoge.',
    );
  }

  final List<HomeworkItem> _homework = [];
  final List<NoticeItem> _notices = [];
  String _myAtt = 'Not Marked';
  String _hwSub = 'Maths';
  final _hwText = TextEditingController();
  final _nTitle = TextEditingController();
  final _nMsg = TextEditingController();

  @override
  void dispose() {
    _hwText.dispose();
    _nTitle.dispose();
    _nMsg.dispose();
    _tNameCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadLiveRoster() async {
    if (!_schoolLoaded) {
      if (mounted) setState(() => _roster = []);
      return;
    }
    final classroom = _selectedClassroom;
    final rows = await ssFetch('ss_students', {
      'select': '*',
      'classroom': 'eq.$classroom',
      'order': 'roll.asc',
      'limit': '200',
    });
    if (!mounted) return;
    final list = rows
        .map(
          (r) => StudentRecord(
            name: (r['name'] ?? '').toString(),
            cls: classroom,
            roll: r['roll'] is int ? r['roll'] as int : 0,
            age: 0,
            father: '',
            attPct: r['att_pct'] is int ? r['att_pct'] as int : 0,
            feesPaid: r['fees_paid'] == true,
            today: 'Present',
          ),
        )
        .toList();
    final now = DateTime.now();
    final todayStr =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final attRows = await ssFetch('ss_attendance', {
      'select': '*',
      'classroom': 'eq.$classroom',
      'att_date': 'eq.$todayStr',
      'order': 'created_at.desc',
      'limit': '200',
    });
    final latest = <String, String>{};
    for (final r in attRows) {
      latest.putIfAbsent(
        (r['student_name'] ?? '').toString(),
        () => (r['status'] ?? '').toString(),
      );
    }
    for (final s in list) {
      final st = latest[s.name];
      if (st != null && st.isNotEmpty) s.today = st;
    }
    if (!mounted) return;
    if (_selectedClassroom != classroom) return;
    setState(() => _roster = list);
  }

  Widget _teacherProfileCard() {
    const subjects = [
      'Maths',
      'Science',
      'English',
      'Hindi',
      'Social Science',
      'Sanskrit',
      'Computer',
    ];
    final mediums = [
      ('Hindi', 'Hindi Medium'),
      ('English', 'English Medium'),
      ('Both', 'Dono (Hindi + English)'),
    ];
    return sectionCard(
      title: 'Meri Profile — Medium aur Classes',
      sub: 'Batao tum kis medium me padhaoge aur kaunsi classes tumhari hain. Ek se zyada classes chun sakte ho.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: const Color(0xFF4F46E5),
                child: Text(
                  _tName.isEmpty ? 'T' : initialsOf(_tName),
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 13,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _tNameCtrl,
                  decoration: fieldDeco('Apna poora naam likho'),
                ),
              ),
              if (_profileSaved)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFDCFCE7),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Text(
                    'Saved',
                    style: TextStyle(
                      color: Color(0xFF166534),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          const Text(
            'Main kis Medium me padhaunga?',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: Color(0xFF17245C),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: mediums.map((m) {
              return ChoiceChip(
                label: Text(m.$2),
                selected: _tMedium == m.$1,
                onSelected: (_) => setState(() => _tMedium = m.$1),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),
          const Text(
            'Subject (ek se zyada chun sakte ho)',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: Color(0xFF17245C),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: subjects.map((s) {
              final sel = _tSubjects.contains(s);
              return FilterChip(
                label: Text(s),
                selected: sel,
                onSelected: (on) => setState(() {
                  if (on) {
                    _tSubjects.add(s);
                  } else {
                    _tSubjects.remove(s);
                  }
                }),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),
          Text(
            'Kaunsi classes padhaunga? — abhi ${_tClasses.length} chuni hain (multiple chun sakte ho)',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: Color(0xFF17245C),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: _liveStructure.classrooms.map((c) {
              final sel = _tClasses.contains(c);
              return FilterChip(
                label: Text(c, style: const TextStyle(fontSize: 12)),
                selected: sel,
                onSelected: (on) => setState(() {
                  if (on) {
                    _tClasses.add(c);
                  } else {
                    _tClasses.remove(c);
                  }
                  if (_tClasses.isNotEmpty &&
                      !_tClasses.contains(_selectedClassroom)) {
                    _selectedClassroom = _tClasses.first;
                    _roster = <StudentRecord>[];
                    if (_schoolLoaded) _loadLiveRoster();
                  }
                }),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 15),
              ),
              onPressed: _saveTeacherProfile,
              child: const Text(
                'Profile Save Karo',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _markAttendance() async {
    if (_tName.isEmpty) {
      showSnack(context, 'Pehle Profile me apna naam likh ke Save karo');
      return;
    }
    setState(() => _myAtt = 'Pending Approval');
    final ok = await ssInsert('ss_attendance', {
      'classroom': '__teacher_attendance__',
      'student_name': _tName,
      'status': 'Pending',
      'marked_by': _tName,
    });
    if (!mounted) return;
    if (!ok) {
      setState(() => _myAtt = 'Not Marked');
      showSnack(
        context,
        'Backend me save nahi hua. Internet/backend check karo',
      );
      return;
    }
    showSnack(
      context,
      'Attendance lag gayi! Principal ke paas approval ke liye gayi hai.',
    );
  }

  Future<void> _submitClass() async {
    // Live: har bacche ki attendance backend me bhejo
    await Future.wait(
      _roster.map(
        (s) => ssInsert('ss_attendance', {
          'classroom': _selectedClassroom,
          'student_name': s.name,
          'status': s.today,
          'marked_by': _tName,
        }),
      ),
    );
    if (!mounted) return;
    await showSuccessDialog(context, 'Class attendance submit ho gayi!');
  }

  void _addHomework() {
    final t = _hwText.text.trim();
    if (t.isEmpty) {
      showSnack(context, 'Homework likho pehle');
      return;
    }
    setState(() {
      _homework.insert(
        0,
        HomeworkItem(sub: _hwSub, text: t, cls: _selectedClassroom),
      );
      _hwText.clear();
    });
    unawaited(
      ssInsert('ss_homework', {
        'classroom': _selectedClassroom,
        'subject': _hwSub,
        'text': t,
      }),
    );
    showSnack(context, 'Homework bhej diya! Student app me live dikhega.');
  }

  void _addNotice() {
    final t = _nTitle.text.trim();
    final m = _nMsg.text.trim();
    if (t.isEmpty || m.isEmpty) {
      showSnack(context, 'Pehle Title aur Message dono likho');
      return;
    }
    setState(() {
      _notices.insert(
        0,
        NoticeItem(
          type: 'general',
          title: t,
          msg: m,
          lang: 'Hinglish',
          from: '${_tName.isEmpty ? 'Teacher' : _tName} (Teacher)',
        ),
      );
      _nTitle.clear();
      _nMsg.clear();
    });
    unawaited(
      ssInsert('ss_notices', {
        'type': 'general',
        'title': t,
        'msg': m,
        'lang': 'Hinglish',
        'from_role': 'Teacher',
      }),
    );
    showSnack(context, 'Notice bhej diya! Sab apps me live dikhega.');
  }

  Widget _attBtn(StudentRecord s, String val) {
    final selected = s.today == val;
    final isPresent = val == 'Present';
    return GestureDetector(
      onTap: () => setState(() => s.today = val),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
        decoration: BoxDecoration(
          color: selected
              ? (isPresent ? const Color(0xFF16A34A) : const Color(0xFFDC2626))
              : Colors.white,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Text(
          val,
          style: TextStyle(
            color: selected ? Colors.white : const Color(0xFF64748B),
            fontSize: 12,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Color badgeBg = const Color(0xFFFEF3C7);
    Color badgeFg = const Color(0xFF92400E);
    if (_myAtt == 'Pending Approval') {
      badgeBg = const Color(0xFFFEF3C7);
      badgeFg = const Color(0xFF92400E);
    }
    if (_myAtt == 'Approved') {
      badgeBg = const Color(0xFFDCFCE7);
      badgeFg = const Color(0xFF166534);
    }
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const FadeSlide(
                child: AppHeader(roleLine: 'Teacher • Staff App'),
              ),
              const SizedBox(height: 12),
              FadeSlide(
                delayMs: 80,
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF4F46E5), Color(0xFF7C3AED)],
                    ),
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x474F46E5),
                        blurRadius: 18,
                        offset: Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 27,
                        backgroundColor: const Color(0xFFF59E0B),
                        child: Text(
                          _tName.isEmpty ? 'T' : initialsOf(_tName),
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 17,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _tName.isEmpty
                                  ? 'Apna naam likho (Profile me)'
                                  : _tName,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            Text(
                              '${_tSubjects.join(', ')} • $_tMedium Medium',
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: badgeBg,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          _myAtt,
                          style: TextStyle(
                            color: badgeFg,
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              FadeSlide(delayMs: 110, child: _teacherProfileCard()),
              FadeSlide(
                delayMs: 140,
                child: sectionCard(
                  title: 'Meri Attendance (1-Tap)',
                  sub: 'Ek tap dabao, Principal ke paas approval jayega. Principal approve karega tabhi confirm hogi.',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF16A34A),
                            padding: const EdgeInsets.symmetric(vertical: 15),
                          ),
                          onPressed: _myAtt == 'Not Marked'
                              ? () => _markAttendance()
                              : null,
                          icon: const Icon(Icons.touch_app),
                          label: Text(
                            _myAtt == 'Approved'
                                ? 'Attendance Approve Ho Gayi'
                                : _myAtt == 'Pending Approval'
                                ? 'Attendance Lag Gayi — Done'
                                : 'Aaj Mai Aa Gaya — Attendance Laga Do',
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      if (_myAtt == 'Pending Approval') ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFFBEB),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: const Color(0xFFFDE68A)),
                          ),
                          child: const Text(
                            'Tumhari attendance Principal ke paas gayi hai. Principal app me jaakar Approve dabao.',
                            style: TextStyle(
                              color: Color(0xFF92400E),
                              fontSize: 13,
                              height: 1.45,
                            ),
                          ),
                        ),
                      ],
                      if (_myAtt == 'Approved') ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF0FDF4),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: const Color(0xFFBBF7D0)),
                          ),
                          child: const Text(
                            'Principal ne aaj ki attendance approve kar di hai.',
                            style: TextStyle(
                              color: Color(0xFF166534),
                              fontSize: 13,
                              height: 1.45,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              FadeSlide(
                delayMs: 200,
                child: sectionCard(
                  title: 'Attendance — $_selectedClassroom',
                  sub: 'Pehle class chuno (tumhari chuni hui classes), fir har bacche ke saamne Present / Absent dabao.',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Class chuno',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF17245C),
                        ),
                      ),
                      const SizedBox(height: 6),
                      dropdownField(
                        _selectedClassroom,
                        _classOptions,
                        _selectClassroom,
                      ),
                      const SizedBox(height: 10),
                      if (_roster.isEmpty)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFFBEB),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: const Color(0xFFFDE68A)),
                          ),
                          child: const Text(
                            'Abhi is class me koi student nahi dikh raha.\nPehle Principal app se School Registration karo, fir yahan classes ke student dikhenge.',
                            style: TextStyle(
                              color: Color(0xFF92400E),
                              fontSize: 13.5,
                              height: 1.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ..._roster.asMap().entries.map((e) {
                        final s = e.value;
                        return Container(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          decoration: const BoxDecoration(
                            border: Border(
                              bottom: BorderSide(color: Color(0xFFF1F5F9)),
                            ),
                          ),
                          child: Row(
                            children: [
                              CircleAvatar(
                                backgroundColor:
                                    kPalette[e.key % kPalette.length],
                                child: Text(
                                  initialsOf(s.name),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      s.name,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 14.5,
                                      ),
                                    ),
                                    Text(
                                      'Roll ${s.roll}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: Color(0xFF64748B),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              _attBtn(s, 'Present'),
                              const SizedBox(width: 6),
                              _attBtn(s, 'Absent'),
                            ],
                          ),
                        );
                      }),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 15),
                          ),
                          onPressed: _roster.isEmpty ? null : _submitClass,
                          child: const Text(
                            'Attendance Submit Karo',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              FadeSlide(
                delayMs: 260,
                child: sectionCard(
                  title: 'Homework bhejo — $_selectedClassroom',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Class',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF17245C),
                        ),
                      ),
                      const SizedBox(height: 6),
                      dropdownField(
                        _selectedClassroom,
                        _classOptions,
                        _selectClassroom,
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Subject',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF17245C),
                        ),
                      ),
                      const SizedBox(height: 6),
                      dropdownField(_hwSub, const [
                        'Maths',
                        'Science',
                        'English',
                        'Hindi',
                      ], (v) => setState(() => _hwSub = v)),
                      const SizedBox(height: 12),
                      const Text(
                        'Homework kya hai?',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF17245C),
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _hwText,
                        decoration: fieldDeco('e.g. Page 42, Q1-Q10 karo'),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFFF59E0B),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          onPressed: _addHomework,
                          child: const Text(
                            'Homework Bhejo',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      if (_homework.isEmpty)
                        const Text(
                          'Abhi koi homework nahi bheja hai. Upar se pehla homework bhejo.',
                          style: TextStyle(
                            color: Color(0xFF64748B),
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ..._homework.map(
                        (h) => Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFFBEB),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: const Color(0xFFFDE68A)),
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEEF2FF),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  h.sub,
                                  style: const TextStyle(
                                    color: Color(0xFF4F46E5),
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  h.text,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              FadeSlide(
                delayMs: 320,
                child: sectionCard(
                  title: 'Notice bhejo',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: _nTitle,
                        decoration: fieldDeco(
                          'Notice Title — e.g. Kal Maths test hai',
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _nMsg,
                        maxLines: 3,
                        decoration: fieldDeco('Message likho...'),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 15),
                          ),
                          onPressed: _addNotice,
                          child: const Text(
                            'Notice Bhejo',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      if (_notices.isEmpty)
                        const Text(
                          'Abhi koi notice nahi hai.',
                          style: TextStyle(
                            color: Color(0xFF64748B),
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ..._notices.map(noticeTile),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/* ==================== STUDENT ==================== */

class ChatMsg {
  final bool me;
  final String text;
  ChatMsg(this.me, this.text);
}

class StudentPage extends StatefulWidget {
  const StudentPage({super.key});

  @override
  State<StudentPage> createState() => _StudentPageState();
}

class _StudentPageState extends State<StudentPage> {
  final List<HomeworkItem> _homework = [];
  final List<NoticeItem> _notices = [];
  String _studentName = '';
  final _studentNameCtrl = TextEditingController();
  int? _remoteAttPct;
  int _myRoll = 0;
  final List<ChatMsg> _chat = [
    ChatMsg(
      false,
      'Namaste! Mai tumhara AI Study Teacher hu. Padhai ka koi bhi sawal pucho — Maths, Science, English, sab chalega.',
    ),
  ];
  // ---- Meri Class / Section / Medium ----
  String _myClass = '8';
  String _mySection = 'B';
  String _myMedium = 'Hindi';
  String _todayStatus = '—';
  String _liveSchoolName = 'Smart School';
  bool _schoolLoaded = false;
  bool _liveLoading = false;
  List<String> _classOpts = const ['6', '7', '8', '9', '10'];
  List<String> _sectionOpts = const ['A', 'B'];
  List<String> _mediumOpts = const ['Hindi', 'English'];

  @override
  void initState() {
    super.initState();
    _loadStudentClass();
    _loadLiveStudentData();
  }

  Future<bool> _loadLiveStudentData() async {
    // Pehle phone me save hua naam/class lao, taaki sahi naam se record mile
    await _loadStudentClass();
    if (!mounted) return false;
    setState(() => _liveLoading = true);
    var gotSchool = false;
    try {
      final results = await Future.wait([
        ssFetch('ss_schools', {
          'select': '*',
          'order': 'created_at.desc',
          'limit': '1',
        }),
        ssFetch('ss_notices', {
          'select': '*',
          'order': 'created_at.desc',
          'limit': '10',
        }),
        ssFetch('ss_homework', {
          'select': '*',
          'order': 'created_at.desc',
          'limit': '10',
        }),
      ]);
      final schools = results[0];
      final notices = results[1];
      final homework = results[2];
      if (!mounted) return _schoolLoaded;
      setState(() {
        if (schools.isNotEmpty) {
          gotSchool = true;
          _schoolLoaded = true;
          final s = structureFromRow(schools.first);
          _liveSchoolName = s.schoolName;
          _classOpts = [
            for (var c = s.fromClass; c <= s.toClass; c++) c.toString(),
          ];
          _sectionOpts = s.sections;
          _mediumOpts = s.mediums;
          if (_classOpts.isNotEmpty && !_classOpts.contains(_myClass)) {
            _myClass = _classOpts.first;
          }
          if (_sectionOpts.isNotEmpty && !_sectionOpts.contains(_mySection)) {
            _mySection = _sectionOpts.first;
          }
          if (_mediumOpts.isNotEmpty && !_mediumOpts.contains(_myMedium)) {
            _myMedium = _mediumOpts.first;
          }
        }
        if (notices.isNotEmpty) {
          _notices
            ..clear()
            ..addAll(noticesFromRows(notices));
        }
        if (homework.isNotEmpty) {
          _homework
            ..clear()
            ..addAll(
              homework.map(
                (r) => HomeworkItem(
                  sub: (r['subject'] ?? 'General').toString(),
                  text: (r['text'] ?? '').toString(),
                  cls: (r['classroom'] ?? '').toString(),
                ),
              ),
            );
        }
      });
      if (_studentName.isNotEmpty) {
        final results2 = await Future.wait([
          ssFetch('ss_attendance', {
            'select': '*',
            'student_name': 'eq.$_studentName',
            'order': 'created_at.desc',
            'limit': '1',
          }),
          ssFetch('ss_students', {
            'select': '*',
            'name': 'eq.$_studentName',
            'order': 'created_at.desc',
            'limit': '1',
          }),
        ]);
        final att = results2[0];
        final stu = results2[1];
        if (!mounted) return gotSchool;
        setState(() {
          if (att.isNotEmpty) {
            _todayStatus = (att.first['status'] ?? _todayStatus).toString();
          }
          if (stu.isNotEmpty) {
            final v = stu.first['att_pct'];
            final rv = stu.first['roll'];
            if (v is int) _remoteAttPct = v;
            if (rv is int) _myRoll = rv;
          }
        });
      }
    } catch (_) {
      // neeche loading band ho jayegi
    }
    if (mounted) setState(() => _liveLoading = false);
    return gotSchool;
  }

  Future<void> _loadStudentClass() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('student_class_v2');
    if (raw == null) return;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _myClass = (m['cls'] ?? '8').toString();
        _mySection = (m['section'] ?? 'B').toString();
        _myMedium = (m['medium'] ?? 'Hindi').toString();
        _studentName = (m['name'] ?? '').toString();
        if (_studentName.isNotEmpty) _studentNameCtrl.text = _studentName;
      });
    } catch (_) {}
  }

  Future<void> _saveStudentClass() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'student_class_v2',
      jsonEncode({
        'cls': _myClass,
        'section': _mySection,
        'medium': _myMedium,
        'name': _studentName,
      }),
    );
  }

  String get _myClassroom => 'Class $_myClass-$_mySection ($_myMedium Medium)';

  final _chatCtrl = TextEditingController();
  final _chatScroll = ScrollController();

  @override
  void dispose() {
    _chatCtrl.dispose();
    _chatScroll.dispose();
    _studentNameCtrl.dispose();
    super.dispose();
  }

  Future<String> _askGroq(String question) async {
    if (kGroqKey.isEmpty) throw Exception('Groq key missing');
    final r = await http
        .post(
          Uri.parse('https://api.groq.com/openai/v1/chat/completions'),
          headers: {
            'Authorization': 'Bearer $kGroqKey',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'model': kGroqModel,
            'messages': [
              {
                'role': 'system',
                'content': 'Tum ek Indian school ke baccho ke AI Study Teacher ho. Jawab Hindi/Hinglish mix me, simple shabdo me, chhota aur saaf do (3-5 line). Maths ho to step-by-step samjhao. Galat ya adult content kabhi mat do. Agar sawal padhai se bahar hai to pyar se padhai ki taraf le jao.',
              },
              {'role': 'user', 'content': question},
            ],
            'temperature': 0.4,
            'max_tokens': 700,
          }),
        )
        .timeout(const Duration(seconds: 30));
    if (r.statusCode != 200) {
      throw Exception('Groq HTTP ${r.statusCode}');
    }
    final decoded = jsonDecode(r.body) as Map<String, dynamic>;
    final choices = decoded['choices'] as List?;
    if (choices == null || choices.isEmpty) {
      throw Exception('Khaali jawab');
    }
    final message = (choices.first as Map<String, dynamic>)['message'] as Map?;
    final content = (message?['content'] ?? '').toString().trim();
    if (content.isEmpty) throw Exception('Khaali jawab');
    return content;
  }

  void _scrollChatBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_chatScroll.hasClients) {
        _chatScroll.animateTo(
          _chatScroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendUser(String raw) async {
    final t = raw.trim();
    if (t.isEmpty) return;
    setState(() {
      _chat.add(ChatMsg(true, t));
      _chat.add(ChatMsg(false, '__thinking__'));
    });
    _chatCtrl.clear();
    _scrollChatBottom();
    String answer;
    try {
      answer = await _askGroq(t);
    } catch (_) {
      answer = 'Abhi AI se jawab nahi mila. Internet check karo aur dobara sawal pucho. (Roz ki free limit khatam ho gayi ho to kal dobara chalega.)';
    }
    if (!mounted) return;
    setState(() {
      final idx = _chat.indexWhere((m) => m.text == '__thinking__');
      if (idx >= 0) {
        _chat[idx] = ChatMsg(false, answer);
      } else {
        _chat.add(ChatMsg(false, answer));
      }
    });
    _scrollChatBottom();
  }

  Widget _barcode() {
    const heights = [
      30.0,
      18.0,
      36.0,
      22.0,
      30.0,
      16.0,
      34.0,
      24.0,
      30.0,
      18.0,
      36.0,
      22.0,
      28.0,
      16.0,
      32.0,
      24.0,
    ];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: heights.asMap().entries.map((e) {
        return Container(
          width: e.key % 3 == 0 ? 4 : 2.5,
          height: e.value,
          margin: const EdgeInsets.only(right: 2.5),
          color: Colors.white,
        );
      }).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FadeSlide(
                child: AppHeader(
                  roleLine: _schoolLoaded
                      ? '$_liveSchoolName • Student App'
                      : 'Student App (live load ho raha hai...)',
                ),
              ),
              const SizedBox(height: 12),
              FadeSlide(
                delayMs: 60,
                child: sectionCard(
                  title: 'Meri Details',
                  sub: 'Apna naam, class, section aur medium chuno — Digital ID card usi ka banega.',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Mera Naam',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF17245C),
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _studentNameCtrl,
                        decoration: fieldDeco('Apna poora naam likho'),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF16A34A),
                            padding: const EdgeInsets.symmetric(vertical: 13),
                          ),
                          onPressed: () {
                            final n = _studentNameCtrl.text.trim();
                            if (n.isEmpty) {
                              showSnack(context, 'Pehle apna naam likho');
                              return;
                            }
                            setState(() => _studentName = n);
                            _saveStudentClass();
                            _loadLiveStudentData();
                            showSnack(
                              context,
                              'Naam save ho gaya! ID card usi ka banega.',
                            );
                          },
                          child: const Text(
                            'Naam Save Karo',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Class',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF17245C),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                dropdownField(_myClass, _classOpts, (v) {
                                  setState(() => _myClass = v);
                                  _saveStudentClass();
                                }),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Section',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF17245C),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                dropdownField(_mySection, _sectionOpts, (v) {
                                  setState(() => _mySection = v);
                                  _saveStudentClass();
                                }),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Medium',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF17245C),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                dropdownField(_myMedium, _mediumOpts, (v) {
                                  setState(() => _myMedium = v);
                                  _saveStudentClass();
                                }),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Tumhari class: $_myClassroom',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF4F46E5),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: _schoolLoaded
                                  ? const Color(0xFFDCFCE7)
                                  : const Color(0xFFFEF3C7),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (_schoolLoaded) ...[
                                  const LiveDot(),
                                  const SizedBox(width: 6),
                                ],
                                Text(
                                  _schoolLoaded
                                      ? 'Live Connected'
                                      : _liveLoading
                                      ? 'Live load ho raha hai...'
                                      : 'Live nahi mila — Refresh dabao',
                                  style: TextStyle(
                                    color: _schoolLoaded
                                        ? const Color(0xFF166534)
                                        : const Color(0xFF92400E),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Spacer(),
                          TextButton.icon(
                            onPressed: _liveLoading
                                ? null
                                : () async {
                                    final ok = await _loadLiveStudentData();
                                    if (!mounted) return;
                                    showSnack(
                                      context,
                                      ok
                                          ? 'Live data aa gaya: $_liveSchoolName'
                                          : 'Backend nahi mila. Internet check karo aur dobara dabao',
                                    );
                                  },
                            icon: const Icon(Icons.refresh, size: 18),
                            label: const Text('Refresh'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              FadeSlide(
                delayMs: 80,
                child: Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [
                        Color(0xFF131E52),
                        Color(0xFF3B2FB8),
                        Color(0xFF7C3AED),
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x55312E81),
                        blurRadius: 24,
                        offset: Offset(0, 12),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${_liveSchoolName.toUpperCase()} • DIGITAL ID CARD',
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 2,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Container(
                            width: 64,
                            height: 64,
                            decoration: BoxDecoration(
                              color: const Color(0xFFF59E0B),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white54,
                                width: 3,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              _studentName.isEmpty
                                  ? '?'
                                  : initialsOf(_studentName),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 22,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _studentName.isEmpty
                                      ? 'Apna Naam Likho'
                                      : _studentName,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 20,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '$_myClassroom • Roll No. $_myRoll',
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 13,
                                  ),
                                ),
                                const Text(
                                  'Session 2026–27',
                                  style: TextStyle(
                                    color: Colors.white70,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      _barcode(),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            '24/7 Available',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 11,
                            ),
                          ),
                          Text(
                            'ID: SS-2026-004',
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              FadeSlide(
                delayMs: 140,
                child: sectionCard(
                  title: 'Meri Attendance',
                  child: Row(
                    children: [
                      TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: (_remoteAttPct ?? 0) / 100),
                        duration: const Duration(milliseconds: 1100),
                        curve: Curves.easeOut,
                        builder: (c, v, _) => SizedBox(
                          width: 86,
                          height: 86,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              CircularProgressIndicator(
                                value: v,
                                strokeWidth: 10,
                                color: const Color(0xFF16A34A),
                                backgroundColor: const Color(0xFFF1F5F9),
                              ),
                              Text(
                                '${_remoteAttPct ?? 0}%',
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w900,
                                  color: Color(0xFF15803D),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Aaj: $_todayStatus',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w900,
                                color: _todayStatus == 'Present'
                                    ? const Color(0xFF16A34A)
                                    : _todayStatus == 'Absent'
                                    ? const Color(0xFFDC2626)
                                    : const Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Teacher jab attendance legi, aaj wali entry yahan update hogi (live version me).',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: Color(0xFF64748B),
                                height: 1.45,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              FadeSlide(
                delayMs: 200,
                child: sectionCard(
                  title: 'Homework',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_homework.isEmpty)
                        const Text(
                          'Abhi koi homework nahi hai. Teacher bhejege to yahan dikhega.',
                          style: TextStyle(
                            color: Color(0xFF64748B),
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ..._homework
                          .map(
                            (h) => Container(
                              margin: const EdgeInsets.only(bottom: 9),
                              padding: const EdgeInsets.all(13),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: const Color(0xFFE2E8F0),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 9,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFEEF2FF),
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                        child: Text(
                                          h.sub,
                                          style: const TextStyle(
                                            color: Color(0xFF4F46E5),
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 9,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF0FDF4),
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                        child: Text(
                                          h.cls,
                                          style: const TextStyle(
                                            color: Color(0xFF166534),
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    h.text,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14.5,
                                      height: 1.4,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                          .toList(),
                    ],
                  ),
                ),
              ),
              FadeSlide(
                delayMs: 260,
                child: sectionCard(
                  title: 'School Notices',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_notices.isEmpty)
                        const Text(
                          'Abhi koi notice nahi hai. School bhejege to yahan dikhega.',
                          style: TextStyle(
                            color: Color(0xFF64748B),
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ..._notices.map(noticeTile),
                    ],
                  ),
                ),
              ),
              FadeSlide(
                delayMs: 320,
                child: sectionCard(
                  title: 'AI Study Teacher',
                  sub: 'Sawal likho, asli AI (Groq) jawab dega. Jawab aane me 2-3 second lag sakta hai.',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        height: 290,
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        padding: const EdgeInsets.all(10),
                        child: ListView.builder(
                          controller: _chatScroll,
                          itemCount: _chat.length,
                          itemBuilder: (c, i) {
                            final msg = _chat[i];
                            return Align(
                              alignment: msg.me
                                  ? Alignment.centerRight
                                  : Alignment.centerLeft,
                              child: Container(
                                margin: const EdgeInsets.only(bottom: 9),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 13,
                                  vertical: 11,
                                ),
                                constraints: BoxConstraints(
                                  maxWidth:
                                      MediaQuery.of(context).size.width * 0.78,
                                ),
                                decoration: BoxDecoration(
                                  color: msg.me
                                      ? const Color(0xFF4F46E5)
                                      : Colors.white,
                                  borderRadius: BorderRadius.only(
                                    topLeft: const Radius.circular(18),
                                    topRight: const Radius.circular(18),
                                    bottomLeft: Radius.circular(
                                      msg.me ? 18 : 6,
                                    ),
                                    bottomRight: Radius.circular(
                                      msg.me ? 6 : 18,
                                    ),
                                  ),
                                  border: msg.me
                                      ? null
                                      : Border.all(
                                          color: const Color(0xFFE2E8F0),
                                        ),
                                ),
                                child: (!msg.me && msg.text == '__thinking__')
                                    ? const Padding(
                                        padding: EdgeInsets.symmetric(
                                          vertical: 6,
                                          horizontal: 2,
                                        ),
                                        child: TypingDots(),
                                      )
                                    : Text(
                                        msg.me
                                            ? msg.text
                                            : 'AI Teacher:\n${msg.text}',
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          height: 1.45,
                                          color: msg.me
                                              ? Colors.white
                                              : const Color(0xFF0F172A),
                                        ),
                                      ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _chatCtrl,
                              decoration: fieldDeco(
                                'Sawal likho... jaise 12 x 9 kitna?',
                              ),
                              onSubmitted: (v) => _sendUser(v),
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 52,
                            height: 52,
                            child: FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF16A34A),
                                padding: EdgeInsets.zero,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                              ),
                              onPressed: () => _sendUser(_chatCtrl.text),
                              child: const Icon(Icons.send, size: 20),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
