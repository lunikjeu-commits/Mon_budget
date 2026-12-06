import 'dart:convert';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String kAppName = 'Mon budget';
const String kVersion = '2.3.0';
const String kCreator = 'lunikapp';

// ═════════════════════════ Palette ═════════════════════════

const Color _cIncome = Color(0xFF2563EB);
const Color _cFixed = Color(0xFF64748B);
const Color _cVar = Color(0xFFF59E0B);
const Color _cCredit = Color(0xFF8B5CF6);
const Color _cSave = Color(0xFF10B981);
const Color _cOut = Color(0xFFEF4444);

// ═════════════════════════ Utilitaires ═════════════════════════

int _seq = 0;
String _newId() => '${DateTime.now().microsecondsSinceEpoch}_${_seq++}';

String _monthKey([DateTime? d]) {
  final n = d ?? DateTime.now();
  return '${n.year}-${n.month.toString().padLeft(2, '0')}';
}

String _nowKey() => _monthKey();

String _dayKey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

const List<String> _monthNames = [
  'Janvier',
  'Février',
  'Mars',
  'Avril',
  'Mai',
  'Juin',
  'Juillet',
  'Août',
  'Septembre',
  'Octobre',
  'Novembre',
  'Décembre',
];

const List<String> _monthShort = [
  'janv.',
  'févr.',
  'mars',
  'avr.',
  'mai',
  'juin',
  'juil.',
  'août',
  'sept.',
  'oct.',
  'nov.',
  'déc.',
];

const List<String> _weekdaysFr = [
  'lundi',
  'mardi',
  'mercredi',
  'jeudi',
  'vendredi',
  'samedi',
  'dimanche',
];

int _keyYear(String k) => int.parse(k.substring(0, 4));
int _keyMonth(String k) => int.parse(k.substring(5, 7));
String _keyOf(int y, int m) => '$y-${m.toString().padLeft(2, '0')}';
String _monthLabel(String k) => '${_monthNames[_keyMonth(k) - 1]} ${_keyYear(k)}';
String _monthLabelLower(String k) =>
    '${_monthNames[_keyMonth(k) - 1].toLowerCase()} ${_keyYear(k)}';

String _addMonths(String k, int n) {
  final total = _keyYear(k) * 12 + (_keyMonth(k) - 1) + n;
  return _keyOf(total ~/ 12, total % 12 + 1);
}

int _monthDiff(String a, String b) =>
    (_keyYear(b) - _keyYear(a)) * 12 + (_keyMonth(b) - _keyMonth(a));

int _daysInMonth(String monthKey) =>
    DateTime(_keyYear(monthKey), _keyMonth(monthKey) + 1, 0).day;

String _dateFr(String iso) {
  final d = DateTime.tryParse(iso);
  if (d == null) return '';
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}

String _dayLabel(String dayKey) {
  final d = DateTime.tryParse(dayKey);
  if (d == null) return dayKey;
  return '${_weekdaysFr[d.weekday - 1]} ${d.day} ${_monthNames[d.month - 1].toLowerCase()}';
}

double _parse(String s) =>
    double.tryParse(s.replaceAll(RegExp(r'\s'), '').replaceAll(',', '.')) ?? 0;

String _eur(double v) {
  final neg = v < -0.004;
  final parts = v.abs().toStringAsFixed(2).split('.');
  final digits = parts[0];
  final buf = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buf.write('\u202F');
    buf.write(digits[i]);
  }
  return '${neg ? '-' : ''}$buf,${parts[1]}\u00A0€';
}

String _num(double v) {
  if (v == 0) return '';
  if (v == v.roundToDouble()) return v.toInt().toString();
  return v.toString().replaceAll('.', ',');
}

String _pct(double v, double base) {
  if (base <= 0) return '';
  return '${(v / base * 100).round()} %';
}

TextStyle _tnum(TextStyle? s) => (s ?? const TextStyle())
    .copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

String _hashPin(String pin) {
  var h = 0x811c9dc5;
  for (final c in 'mb${pin}budget'.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0xFFFFFFFF;
  }
  return h.toRadixString(16);
}

// ═════════════════════════ Modèles ═════════════════════════

class Income {
  Income({
    required this.id,
    required this.name,
    required this.amount,
    this.month,
    this.day = 0,
    this.every = 1,
    this.start,
  });
  final String id;
  String name;
  double amount;

  /// null = revenu qui se répète ; sinon "AAAA-MM" = reçu une seule fois ce mois-là.
  String? month;

  /// Jour de réception d'un revenu ponctuel (0 = non précisé).
  int day;

  /// Fréquence d'un revenu qui se répète, en mois (1, 2, 3 ou 6).
  int every;

  /// Un mois où le versement a lieu ("AAAA-MM"), repère pour la fréquence.
  String? start;

  bool dueIn(String key) =>
      month == null ? _isDue(every, start, key) : month == key;

  bool appliesTo(String key) => dueIn(key);

  DateTime? get date {
    final m = month;
    if (m == null) return null;
    var d = day > 0 ? day : 1;
    final max = _daysInMonth(m);
    if (d > max) d = max;
    return DateTime(_keyYear(m), _keyMonth(m), d);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'amount': amount,
        'month': month,
        'day': day,
        'every': every,
        'start': start,
      };

  factory Income.fromJson(Map<String, dynamic> j) => Income(
        id: j['id'] as String,
        name: j['name'] as String,
        amount: (j['amount'] as num).toDouble(),
        month: j['month'] as String?,
        day: ((j['day'] ?? 0) as num).toInt(),
        every: ((j['every'] ?? 1) as num).toInt(),
        start: j['start'] as String?,
      );
}

/// Vrai si un paiement (ou versement) tombe le mois donné.
bool _isDue(int every, String? start, String key) {
  if (every <= 1 || start == null) return true;
  return _monthDiff(start, key) % every == 0;
}

/// Prochain mois (à partir de ce mois-ci) où le paiement a lieu.
String? _nextDue(int every, String? start) {
  final now = _nowKey();
  for (var i = 0; i < 12; i++) {
    final m = _addMonths(now, i);
    if (_isDue(every, start, m)) return m;
  }
  return null;
}

String _freqChipLabel(int e) {
  if (e == 2) return 'Bimestriel (2 mois)';
  if (e == 3) return 'Trimestriel (3 mois)';
  if (e == 6) return 'Semestriel (6 mois)';
  if (e <= 1) return 'Chaque mois';
  return 'Tous les $e mois';
}

String _freqShort(int e) {
  if (e == 2) return 'Bimestriel';
  if (e == 3) return 'Trimestriel';
  if (e == 6) return 'Semestriel';
  if (e <= 1) return 'Chaque mois';
  return 'Tous les $e mois';
}

String _freqSubtitle(int every, String? start, {required String noun}) {
  if (every <= 1) return 'Chaque mois';
  if (_isDue(every, start, _nowKey())) {
    return '${_freqShort(every)} · $noun ce mois-ci';
  }
  final next = _nextDue(every, start);
  return next == null
      ? _freqShort(every)
      : '${_freqShort(every)} · prochain $noun : ${_monthLabelLower(next)}';
}

class Charge {
  Charge({
    required this.id,
    required this.name,
    required this.amount,
    this.day = 0,
    this.every = 1,
    this.start,
  });
  final String id;
  String name;
  double amount;
  int day;

  /// Fréquence en mois : 1 = chaque mois, 2 = bimestriel, 3 = trimestriel, 6 = semestriel.
  int every;

  /// Un mois où le paiement a lieu ("AAAA-MM"), repère pour la fréquence.
  String? start;

  bool dueIn(String key) => _isDue(every, start, key);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'amount': amount,
        'day': day,
        'every': every,
        'start': start,
      };

  factory Charge.fromJson(Map<String, dynamic> j) => Charge(
        id: j['id'] as String,
        name: j['name'] as String,
        amount: (j['amount'] as num).toDouble(),
        day: ((j['day'] ?? 0) as num).toInt(),
        every: ((j['every'] ?? 1) as num).toInt(),
        start: j['start'] as String?,
      );
}

String _chargeSubtitle(Charge c) {
  if (c.every <= 1) return c.day > 0 ? 'Le ${c.day} du mois' : 'Chaque mois';
  final base = _freqSubtitle(c.every, c.start, noun: 'paiement');
  return (c.day > 0 && c.dueIn(_nowKey())) ? '$base · le ${c.day}' : base;
}

// ───── Dépenses variables ─────

const List<String> _varCategories = [
  'Courses',
  'Carburant',
  'Restauration',
  'Plaisir',
  'Santé',
  'Assurance',
  'Auto',
  'Factures',
  'Autres frais',
];

const List<Color> _varPalette = [
  Color(0xFF16A34A),
  Color(0xFFEA580C),
  Color(0xFFDB2777),
  Color(0xFF7C3AED),
  Color(0xFF0891B2),
  Color(0xFF0D9488),
  Color(0xFFB45309),
  Color(0xFFCA8A04),
  Color(0xFF94A3B8),
];

IconData _varIcon(String c) {
  if (c == 'Courses') return Icons.shopping_cart_outlined;
  if (c == 'Carburant') return Icons.local_gas_station_outlined;
  if (c == 'Restauration') return Icons.restaurant_outlined;
  if (c == 'Plaisir') return Icons.celebration_outlined;
  if (c == 'Santé') return Icons.medical_services_outlined;
  if (c == 'Assurance') return Icons.shield_outlined;
  if (c == 'Auto') return Icons.directions_car_outlined;
  if (c == 'Factures') return Icons.receipt_long_outlined;
  return Icons.more_horiz;
}

Color _varColor(String c) {
  final i = _varCategories.indexOf(c);
  return _varPalette[i < 0 ? _varPalette.length - 1 : i];
}

/// Anciens noms de catégories → nouveaux noms.
String _normalizeCat(String c) {
  if (_varCategories.contains(c)) return c;
  if (c == 'Restaurants & sorties') return 'Restauration';
  if (c == 'Loisirs') return 'Plaisir';
  if (c == 'Auto (entretien)') return 'Auto';
  return 'Autres frais';
}

/// Listes de choix proposées pour chaque catégorie (Carburant : pas de liste).
const Map<String, List<String>> _varOptions = {
  'Courses': [
    'Leclerc',
    'Carrefour',
    'Intermarché',
    'Auchan',
    'Lidl',
    'Aldi',
    'Super U',
    'Casino / Monoprix',
    'Boulangerie',
    'Boucherie / charcuterie',
    'Marché / primeur',
    'Drive',
    'Épicerie',
    'Hygiène / entretien',
  ],
  'Restauration': [
    "McDonald's",
    'Burger King',
    'KFC',
    'Quick',
    'Subway',
    'Snack / sandwicherie',
    'Kebab',
    'Pizzeria',
    'Restaurant chinois / asiatique',
    'Grillade / steakhouse',
    'Restaurant',
    'Brasserie',
    'Plat à emporter',
    'Livraison (Uber Eats, Deliveroo…)',
    'Boulangerie / viennoiserie',
    'Bar / café',
  ],
  'Plaisir': [
    'Shopping',
    'Animaux',
    'Cinéma',
    'Concert / spectacle',
    'Jeux vidéo',
    'Sport / salle',
    'Sortie / loisirs',
    'Voyage / week-end',
    'Coiffeur / beauté',
    'Cadeau',
    'Culture / livres',
  ],
  'Santé': [
    'Médecin',
    'Pharmacie',
    'Dentiste',
    'Opticien / lunettes',
    'Kiné / ostéo',
    'Analyses / radio',
    'Hôpital',
    'Autre frais de santé',
  ],
  'Assurance': [
    'Assurance auto',
    'Assurance habitation',
    'Assurance santé',
    'Mutuelle',
    'Assurance vie',
    'Assurance scolaire',
    'Assurance moto',
    'Assurance emprunteur',
    'Assurance téléphone',
    'Protection juridique',
    'Responsabilité civile',
    'Assurance animaux',
    'Assurance voyage',
    'Autre assurance',
  ],
  'Auto': [
    'Vidange',
    'Pneus',
    'Plaquettes de frein',
    'Disques de frein',
    'Kit d’embrayage',
    'Kit de distribution',
    'Balais d’essuie-glace',
    'Batterie',
    'Filtres',
    'Parallélisme',
    'Équilibrage',
    'Contrôle technique',
    'Révision complète',
    'Amortisseurs',
    'Climatisation',
    'Échappement',
    'Éclairage / ampoules',
    'Réparation carrosserie',
    'Pièces / accessoires',
    'Lavage',
  ],
  'Factures': [
    'Électricité',
    'Eau',
    'Gaz',
    'Internet / box',
    'Téléphone / forfait mobile',
    'Abonnement (streaming, salle…)',
    'Chauffage / fioul',
    'Impôts / taxes',
    'Cantine / école',
    'Autre facture',
  ],
  'Autres frais': [
    'Bricolage',
    'Jardinage',
    'Maison / déco',
    'Électroménager',
    'Vêtements',
    'Cadeau',
    'Enfants / école',
    'Administratif',
    'Divers',
  ],
};

/// Sources de revenus proposées dans la liste.
const List<String> _incomeOptions = [
  'Salaire',
  'Prime',
  'Heures supplémentaires',
  'Job / mission',
  'Intérim',
  'CAF (allocations)',
  'RSA',
  'Prime d’activité',
  'ARE (France Travail / Pôle emploi)',
  'Indemnités journalières',
  'Retraite',
  'Pension alimentaire',
  'Remboursement',
  'Vente (Leboncoin, Vinted…)',
  'Loyer perçu',
  'Cadeau / don',
];

class VarExpense {
  VarExpense({
    required this.id,
    required this.date,
    required this.category,
    required this.amount,
    this.note = '',
  });
  final String id;

  /// "AAAA-MM-JJ"
  String date;
  String category;
  double amount;
  String note;

  String get month => date.length >= 7 ? date.substring(0, 7) : _nowKey();

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date,
        'category': category,
        'amount': amount,
        'note': note,
      };

  factory VarExpense.fromJson(Map<String, dynamic> j) {
    final cat = (j['category'] ?? 'Autres frais') as String;
    return VarExpense(
      id: j['id'] as String,
      date: (j['date'] ?? _dayKey(DateTime.now())) as String,
      category: _normalizeCat(cat),
      amount: (j['amount'] as num).toDouble(),
      note: (j['note'] ?? '') as String,
    );
  }
}

// ───── Crédits ─────

const List<String> _creditKinds = ['fois', 'perso', 'auto', 'immo', 'autre'];

String _creditKindLabel(String k) {
  if (k == 'fois') return 'Paiement en plusieurs fois';
  if (k == 'perso') return 'Crédit personnel';
  if (k == 'auto') return 'Crédit auto';
  if (k == 'immo') return 'Crédit immobilier';
  return 'Autre crédit';
}

IconData _creditKindIcon(String k) {
  if (k == 'fois') return Icons.credit_card;
  if (k == 'perso') return Icons.person_outline;
  if (k == 'auto') return Icons.directions_car_outlined;
  if (k == 'immo') return Icons.home_outlined;
  return Icons.receipt_long_outlined;
}

class Credit {
  Credit({
    required this.id,
    required this.kind,
    required this.name,
    required this.total,
    required this.months,
    required this.monthly,
    required this.start,
  });
  final String id;
  String kind;
  String name;

  /// Montant total à rembourser.
  double total;
  int months;
  double monthly;

  /// Mois du premier prélèvement "AAAA-MM".
  String start;

  String get endMonth => _addMonths(start, months - 1);

  bool dueIn(String key) =>
      key.compareTo(start) >= 0 && key.compareTo(endMonth) <= 0;

  double amountDue(String key) => dueIn(key) ? monthly : 0;

  /// Numéro de la mensualité du mois donné (0 si pas commencé).
  int indexIn(String key) {
    if (key.compareTo(start) < 0) return 0;
    final d = _monthDiff(start, key) + 1;
    return d > months ? months : d;
  }

  int countAfter(String key) => months - indexIn(key);
  double remainingAfter(String key) => countAfter(key) * monthly;
  bool finished(String key) => key.compareTo(endMonth) > 0;
  bool notStarted(String key) => key.compareTo(start) < 0;

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind,
        'name': name,
        'total': total,
        'months': months,
        'monthly': monthly,
        'start': start,
      };

  factory Credit.fromJson(Map<String, dynamic> j) => Credit(
        id: j['id'] as String,
        kind: (j['kind'] ?? 'autre') as String,
        name: (j['name'] ?? '') as String,
        total: ((j['total'] ?? 0) as num).toDouble(),
        months: ((j['months'] ?? 1) as num).toInt(),
        monthly: ((j['monthly'] ?? 0) as num).toDouble(),
        start: (j['start'] ?? _nowKey()) as String,
      );
}

class Deposit {
  Deposit({
    required this.id,
    required this.month,
    required this.date,
    required this.amount,
    required this.kind,
  });
  final String id;
  final String month;
  final String date;
  double amount;

  /// 'mensuel' ou 'libre'
  final String kind;

  bool get isMonthly => kind == 'mensuel';

  Map<String, dynamic> toJson() => {
        'id': id,
        'month': month,
        'date': date,
        'amount': amount,
        'kind': kind,
      };

  factory Deposit.fromJson(Map<String, dynamic> j) => Deposit(
        id: j['id'] as String,
        month: j['month'] as String,
        date: j['date'] as String,
        amount: (j['amount'] as num).toDouble(),
        kind: (j['kind'] ?? 'libre') as String,
      );
}

class SnapItem {
  const SnapItem(this.name, this.amount);
  final String name;
  final double amount;

  Map<String, dynamic> toJson() => {'n': name, 'a': amount};
  factory SnapItem.fromJson(Map<String, dynamic> j) => SnapItem(
        (j['n'] ?? '') as String,
        ((j['a'] ?? 0) as num).toDouble(),
      );
}

List<SnapItem>? _parseItems(dynamic v) {
  if (v == null) return null;
  return (v as List)
      .map((e) => SnapItem.fromJson(e as Map<String, dynamic>))
      .toList();
}

List<Map<String, dynamic>>? _itemsJson(List<SnapItem>? items) =>
    items?.map((e) => e.toJson()).toList();

class Snapshot {
  const Snapshot({
    required this.income,
    required this.charges,
    required this.saved,
    this.incomeRec = 0,
    this.variable = 0,
    this.credits = 0,
    this.incomeItems,
    this.chargeItems,
    this.creditItems,
  });

  /// Total des revenus du mois (fixes + ponctuels).
  final double income;

  /// Part des revenus fixes (le reste vient des revenus ponctuels datés).
  final double incomeRec;
  final double charges;
  final double variable;
  final double credits;
  final double saved;

  /// Détails conservés mois par mois (null = non disponible pour ce mois).
  final List<SnapItem>? incomeItems;
  final List<SnapItem>? chargeItems;
  final List<SnapItem>? creditItems;

  double get outflow => charges + variable + credits;

  /// Solde du mois (sans le report du mois précédent).
  double get balance => income - outflow - saved;

  Snapshot copyWith({double? income, double? variable, double? saved}) =>
      Snapshot(
        income: income ?? this.income,
        incomeRec: incomeRec,
        charges: charges,
        variable: variable ?? this.variable,
        credits: credits,
        saved: saved ?? this.saved,
        incomeItems: incomeItems,
        chargeItems: chargeItems,
        creditItems: creditItems,
      );
}

class Livret {
  Livret({
    required this.id,
    required this.name,
    required this.goal,
    required this.monthly,
    required this.saved,
    this.target,
    List<Deposit>? history,
  }) : history = history ?? [];

  final String id;
  String name;
  double goal;
  double monthly;
  double saved;

  /// Mois d'objectif "AAAA-MM" (facultatif).
  String? target;
  final List<Deposit> history;

  double get remaining => (goal - saved) < 0 ? 0 : goal - saved;
  double get progress =>
      goal <= 0 ? 0 : (saved / goal).clamp(0.0, 1.0).toDouble();
  bool get goalReached => goal > 0 && saved >= goal;

  Deposit? get monthlyDepositThisMonth {
    final key = _nowKey();
    for (final d in history) {
      if (d.isMonthly && d.month == key) return d;
    }
    return null;
  }

  bool get validatedThisMonth => monthlyDepositThisMonth != null;

  /// Montant qui sera réellement versé ce mois-ci (plafonné à ce qui reste).
  double get nextPayment {
    if (goal <= 0) return monthly;
    return monthly < remaining ? monthly : remaining;
  }

  int? get monthsLeftToTarget {
    if (target == null) return null;
    var n = _monthDiff(_nowKey(), target!) + 1;
    if (validatedThisMonth) n -= 1;
    return n;
  }

  bool get targetPassed {
    final n = monthsLeftToTarget;
    return n != null && n <= 0 && remaining > 0;
  }

  double? get requiredMonthly {
    final n = monthsLeftToTarget;
    if (n == null || n <= 0 || remaining <= 0) return null;
    return remaining / n;
  }

  String? get estimatedEnd {
    if (monthly <= 0 || remaining <= 0) return null;
    final payments = (remaining / monthly - 1e-9).ceil();
    final offset = validatedThisMonth ? payments : payments - 1;
    return _addMonths(_nowKey(), offset < 0 ? 0 : offset);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'goal': goal,
        'monthly': monthly,
        'saved': saved,
        'target': target,
        'history': history.map((d) => d.toJson()).toList(),
      };

  factory Livret.fromJson(Map<String, dynamic> j) {
    final history = <Deposit>[];
    if (j['history'] != null) {
      for (final e in j['history'] as List) {
        history.add(Deposit.fromJson(e as Map<String, dynamic>));
      }
    } else {
      final vm = j['validatedMonth'] as String?;
      final va = ((j['validatedAmount'] ?? 0) as num).toDouble();
      if (vm != null && va > 0) {
        history.add(Deposit(
          id: _newId(),
          month: vm,
          date: '$vm-01T00:00:00',
          amount: va,
          kind: 'mensuel',
        ));
      }
    }
    return Livret(
      id: j['id'] as String,
      name: j['name'] as String,
      goal: (j['goal'] as num).toDouble(),
      monthly: (j['monthly'] as num).toDouble(),
      saved: (j['saved'] as num).toDouble(),
      target: j['target'] as String?,
      history: history,
    );
  }
}

// ═════════════════════════ Stockage / état ═════════════════════════

class BudgetStore extends ChangeNotifier {
  BudgetStore._(this._prefs);

  static const _key = 'budget_data_v1';
  final SharedPreferences _prefs;

  final List<Income> incomes = [];
  final List<Charge> charges = [];
  final List<VarExpense> variables = [];
  final List<Credit> credits = [];
  final List<Livret> livrets = [];
  final Map<String, Snapshot> snapshots = {};
  final Map<String, double> carryOverrides = {};
  String? carryStart;
  ThemeMode themeMode = ThemeMode.system;
  String? pinHash;
  int reminderDay = 0;

  static Future<BudgetStore> load() async {
    final prefs = await SharedPreferences.getInstance();
    final store = BudgetStore._(prefs);
    final raw = prefs.getString(_key);
    if (raw != null) {
      try {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        store._apply(j);
        final t = ((j['theme'] ?? 0) as num).toInt();
        store.themeMode = ThemeMode.values[t < 0 || t > 2 ? 0 : t];
        store.pinHash = j['pin'] as String?;
        store.reminderDay = ((j['reminderDay'] ?? 0) as num).toInt();
      } catch (_) {
        // Données illisibles : on repart de zéro.
      }
    }
    store._ensureCarryStart();
    store._rollover();
    store._save();
    return store;
  }

  void _apply(Map<String, dynamic> j) {
    final newIncomes = <Income>[];
    final newCharges = <Charge>[];
    final newVars = <VarExpense>[];
    final newCredits = <Credit>[];
    final newLivrets = <Livret>[];
    final newSnaps = <String, Snapshot>{};

    if (j['incomes'] != null) {
      for (final e in j['incomes'] as List) {
        newIncomes.add(Income.fromJson(e as Map<String, dynamic>));
      }
    } else {
      final oldSalary = ((j['salary'] ?? 0) as num).toDouble();
      if (oldSalary > 0) {
        newIncomes
            .add(Income(id: _newId(), name: 'Salaire', amount: oldSalary));
      }
    }
    for (final e in (j['charges'] ?? []) as List) {
      newCharges.add(Charge.fromJson(e as Map<String, dynamic>));
    }
    for (final e in (j['variables'] ?? []) as List) {
      newVars.add(VarExpense.fromJson(e as Map<String, dynamic>));
    }
    for (final e in (j['credits'] ?? []) as List) {
      newCredits.add(Credit.fromJson(e as Map<String, dynamic>));
    }
    for (final e in (j['livrets'] ?? []) as List) {
      newLivrets.add(Livret.fromJson(e as Map<String, dynamic>));
    }
    final rawSnaps = (j['snapshots'] ?? <String, dynamic>{}) as Map;
    rawSnaps.forEach((k, v) {
      final m = v as Map;
      final total = (m['income'] as num).toDouble();
      double rec;
      if (m['incomeRec'] != null) {
        rec = (m['incomeRec'] as num).toDouble();
      } else {
        var one = 0.0;
        for (final i in newIncomes) {
          if (i.month == k) one += i.amount;
        }
        rec = total - one;
        if (rec < 0) rec = 0;
      }
      newSnaps[k as String] = Snapshot(
        income: total,
        incomeRec: rec,
        charges: (m['charges'] as num).toDouble(),
        saved: (m['saved'] as num).toDouble(),
        variable: ((m['variable'] ?? 0) as num).toDouble(),
        credits: ((m['credits'] ?? 0) as num).toDouble(),
        incomeItems: _parseItems(m['incomeItems']),
        chargeItems: _parseItems(m['chargeItems']),
        creditItems: _parseItems(m['creditItems']),
      );
    });

    incomes
      ..clear()
      ..addAll(newIncomes);
    charges
      ..clear()
      ..addAll(newCharges);
    variables
      ..clear()
      ..addAll(newVars);
    credits
      ..clear()
      ..addAll(newCredits);
    livrets
      ..clear()
      ..addAll(newLivrets);
    snapshots
      ..clear()
      ..addAll(newSnaps);
    carryStart = j['carryStart'] as String?;
    carryOverrides.clear();
    final rawCarry = (j['carryOverrides'] ?? <String, dynamic>{}) as Map;
    rawCarry.forEach((k, v) {
      carryOverrides[k as String] = (v as num).toDouble();
    });
  }

  Map<String, dynamic> _data() => {
        'version': 4,
        'carryStart': carryStart,
        'carryOverrides': carryOverrides,
        'incomes': incomes.map((e) => e.toJson()).toList(),
        'charges': charges.map((e) => e.toJson()).toList(),
        'variables': variables.map((e) => e.toJson()).toList(),
        'credits': credits.map((e) => e.toJson()).toList(),
        'livrets': livrets.map((e) => e.toJson()).toList(),
        'snapshots': snapshots.map((k, v) => MapEntry(k, {
              'income': v.income,
              'incomeRec': v.incomeRec,
              'charges': v.charges,
              'variable': v.variable,
              'credits': v.credits,
              'saved': v.saved,
              'incomeItems': _itemsJson(v.incomeItems),
              'chargeItems': _itemsJson(v.chargeItems),
              'creditItems': _itemsJson(v.creditItems),
            })),
      };

  Future<void> _save() async {
    await _prefs.setString(
      _key,
      jsonEncode({
        ..._data(),
        'theme': themeMode.index,
        'pin': pinHash,
        'reminderDay': reminderDay,
      }),
    );
  }

  /// Au premier lancement de cette version, le report démarre au dernier mois
  /// déjà enregistré : son solde est reporté sur le mois en cours.
  void _ensureCarryStart() {
    if (carryStart != null) return;
    final now = _nowKey();
    String? latest;
    for (final k in snapshots.keys) {
      if (k.compareTo(now) < 0 && (latest == null || k.compareTo(latest) > 0)) {
        latest = k;
      }
    }
    carryStart = latest ?? now;
  }

  void _rollover() {
    _fillGaps();
    _updateSnapshot();
  }

  /// Crée les mois sautés (application non ouverte) à partir des éléments fixes.
  void _fillGaps() {
    final now = _nowKey();
    String? last;
    for (final k in snapshots.keys) {
      if (k.compareTo(now) < 0 && (last == null || k.compareTo(last) > 0)) {
        last = k;
      }
    }
    if (last == null) return;
    var m = _addMonths(last, 1);
    while (m.compareTo(now) < 0) {
      if (!snapshots.containsKey(m)) snapshots[m] = _buildSnapshot(m);
      m = _addMonths(m, 1);
    }
  }

  Snapshot _buildSnapshot(String key) {
    final rec = incomeRecIn(key);
    return Snapshot(
      income: rec + oneTimeIncomeOf(key),
      incomeRec: rec,
      charges: chargesIn(key),
      variable: variableTotalOf(key),
      credits: creditsDueIn(key),
      saved: depositsTotalOf(key),
      incomeItems: [
        for (final i in incomes)
          if (i.month == null && i.dueIn(key)) SnapItem(i.name, i.amount),
      ],
      chargeItems: [
        for (final c in sortedCharges)
          if (c.dueIn(key))
            SnapItem(c.day > 0 ? '${c.name} (le ${c.day})' : c.name, c.amount),
      ],
      creditItems: [
        for (final c in credits)
          if (c.dueIn(key))
            SnapItem('${c.name} · mensualité ${c.indexIn(key)}/${c.months}',
                c.monthly),
      ],
    );
  }

  void _updateSnapshot() {
    final key = _nowKey();
    final s = _buildSnapshot(key);
    if (s.income == 0 &&
        s.charges == 0 &&
        s.variable == 0 &&
        s.credits == 0 &&
        s.saved == 0) {
      snapshots.remove(key);
    } else {
      snapshots[key] = s;
    }
  }

  /// Met à jour les totaux d'un mois passé après l'ajout ou la correction
  /// d'un revenu, d'une dépense ou d'un versement de ce mois-là.
  void _refreshMonth(String month) {
    if (month == _nowKey()) return;
    final s = snapshots[month];
    if (s == null) return;
    snapshots[month] = s.copyWith(
      income: s.incomeRec + oneTimeIncomeOf(month),
      variable: variableTotalOf(month),
      saved: depositsTotalOf(month),
    );
  }

  void _changed() {
    _updateSnapshot();
    notifyListeners();
    _save();
  }

  void refresh() {
    _rollover();
    notifyListeners();
    _save();
  }

  // ───── Calculs ─────

  List<Income> get incomesThisMonth {
    final k = _nowKey();
    return incomes.where((i) => i.appliesTo(k)).toList();
  }

  double incomeRecIn(String month) => incomes
      .where((i) => i.month == null && i.dueIn(month))
      .fold(0.0, (s, i) => s + i.amount);

  double get incomeRecThisMonth => incomeRecIn(_nowKey());

  double oneTimeIncomeOf(String month) => incomes
      .where((i) => i.month == month)
      .fold(0.0, (s, i) => s + i.amount);

  List<Income> oneTimeIncomesOf(String month) {
    final list = incomes.where((i) => i.month == month).toList();
    list.sort((a, b) => a.day.compareTo(b.day));
    return list;
  }

  double get incomeThisMonth => incomeRecThisMonth + oneTimeIncomeOf(_nowKey());

  /// Revenus affichés : fixes, reçus ce mois-ci et reçus il y a moins de 40 jours.
  List<Income> get incomesVisible {
    final now = _nowKey();
    final t = DateTime.now();
    final today = DateTime.utc(t.year, t.month, t.day);
    final list = incomes.where((i) {
      if (i.month == null || i.month == now) return true;
      final d = i.date;
      if (d == null) return false;
      final diff =
          today.difference(DateTime.utc(d.year, d.month, d.day)).inDays;
      return diff >= 0 && diff <= 40;
    }).toList();
    list.sort((a, b) {
      if (a.month == null && b.month != null) return -1;
      if (a.month != null && b.month == null) return 1;
      final da = a.date;
      final db = b.date;
      if (da == null || db == null) return a.name.compareTo(b.name);
      return db.compareTo(da);
    });
    return list;
  }

  double chargesIn(String month) => charges
      .where((c) => c.dueIn(month))
      .fold(0.0, (s, c) => s + c.amount);

  /// Charges fixes dues ce mois-ci (les paiements périodiques n'y figurent que le mois où ils tombent).
  double get totalCharges => chargesIn(_nowKey());

  List<Charge> get sortedCharges {
    final list = [...charges];
    list.sort((a, b) {
      if (a.day == 0 && b.day == 0) return a.name.compareTo(b.name);
      if (a.day == 0) return 1;
      if (b.day == 0) return -1;
      return a.day.compareTo(b.day);
    });
    return list;
  }

  double get chargesStillToCome {
    final today = DateTime.now().day;
    return charges
        .where((c) => c.day > today && c.dueIn(_nowKey()))
        .fold(0.0, (s, c) => s + c.amount);
  }

  bool get hasDatedCharges => charges.any((c) => c.day > 0);

  // Dépenses variables
  List<VarExpense> get variablesThisMonth {
    final k = _nowKey();
    final list = variables.where((v) => v.month == k).toList();
    list.sort((a, b) {
      final c = b.date.compareTo(a.date);
      return c != 0 ? c : b.id.compareTo(a.id);
    });
    return list;
  }

  double variableTotalOf(String month) => variables
      .where((v) => v.month == month)
      .fold(0.0, (s, v) => s + v.amount);

  double get variableThisMonth => variableTotalOf(_nowKey());

  List<VarExpense> variablesOf(String month) {
    final list = variables.where((v) => v.month == month).toList();
    list.sort((a, b) {
      final c = b.date.compareTo(a.date);
      return c != 0 ? c : b.id.compareTo(a.id);
    });
    return list;
  }

  Map<String, double> variableByCategory(String month) {
    final m = <String, double>{};
    for (final v in variables) {
      if (v.month == month) {
        m[v.category] = (m[v.category] ?? 0) + v.amount;
      }
    }
    return m;
  }

  // Crédits
  double creditsDueIn(String month) =>
      credits.fold(0.0, (s, c) => s + c.amountDue(month));

  double get creditsThisMonth => creditsDueIn(_nowKey());

  double get totalCreditLeft {
    final k = _nowKey();
    return credits.fold(0.0, (s, c) => s + c.remainingAfter(k));
  }

  String? get lastCreditEnd {
    final k = _nowKey();
    String? m;
    for (final c in credits) {
      if (!c.finished(k)) {
        if (m == null || c.endMonth.compareTo(m) > 0) m = c.endMonth;
      }
    }
    return m;
  }

  List<Credit> get sortedCredits {
    final k = _nowKey();
    final list = [...credits];
    list.sort((a, b) {
      final fa = a.finished(k) ? 1 : 0;
      final fb = b.finished(k) ? 1 : 0;
      if (fa != fb) return fa.compareTo(fb);
      return a.endMonth.compareTo(b.endMonth);
    });
    return list;
  }

  // Épargne
  double depositsTotalOf(String month) {
    var s = 0.0;
    for (final l in livrets) {
      for (final d in l.history) {
        if (d.month == month) s += d.amount;
      }
    }
    return s;
  }

  double get depositsThisMonth => depositsTotalOf(_nowKey());

  /// Versements d'un mois : (nom du livret, versement), du plus récent au plus ancien.
  List<MapEntry<String, Deposit>> depositsOf(String month) {
    final list = <MapEntry<String, Deposit>>[];
    for (final l in livrets) {
      for (final d in l.history) {
        if (d.month == month) list.add(MapEntry(l.name, d));
      }
    }
    list.sort((a, b) => b.value.date.compareTo(a.value.date));
    return list;
  }

  double get totalSaved => livrets.fold(0.0, (s, l) => s + l.saved);
  double get totalGoals => livrets.fold(0.0, (s, l) => s + l.goal);

  double get plannedSavings => livrets
      .where((l) => !l.validatedThisMonth && !l.goalReached)
      .fold(0.0, (s, l) => s + l.nextPayment);

  double get outflowThisMonth =>
      totalCharges + variableThisMonth + creditsThisMonth + depositsThisMonth;

  /// Solde du mois (sans le report).
  double get netThisMonth => incomeThisMonth - outflowThisMonth;

  double get carryInThisMonth => carryInOf(_nowKey());

  bool get hasCarryOverride => carryOverrides.containsKey(_nowKey());

  /// Solde disponible = report du mois précédent + revenus − toutes les sorties du mois.
  double get balance => carryInThisMonth + netThisMonth;

  /// Report : solde restant du mois précédent, repris à l'ouverture d'un mois.
  double carryInOf(String month) {
    final o = carryOverrides[month];
    if (o != null) return o;
    final start = carryStart;
    if (start != null && month.compareTo(start) <= 0) return 0;
    String? prevKey;
    for (final k in snapshots.keys) {
      if (k.compareTo(month) < 0 &&
          (prevKey == null || k.compareTo(prevKey) > 0)) {
        prevKey = k;
      }
    }
    if (prevKey == null) return 0;
    if (start != null && prevKey.compareTo(start) < 0) return 0;
    return closingOf(prevKey);
  }

  /// Solde de fin de mois = report + revenus − sorties du mois.
  double closingOf(String month) {
    final s = snapshots[month];
    return carryInOf(month) + (s == null ? 0.0 : s.balance);
  }

  List<String> monthsWithData() {
    final set = <String>{_nowKey(), ...snapshots.keys};
    final list = set.toList()..sort();
    return list;
  }

  int get pendingPaymentsCount => livrets
      .where((l) => !l.validatedThisMonth && !l.goalReached && l.nextPayment > 0)
      .length;

  bool get needsReminder =>
      reminderDay > 0 &&
      DateTime.now().day >= reminderDay &&
      pendingPaymentsCount > 0;

  Map<String, double> depositsByLivret(String month) {
    final m = <String, double>{};
    for (final l in livrets) {
      var s = 0.0;
      for (final d in l.history) {
        if (d.month == month) s += d.amount;
      }
      if (s != 0) m[l.name] = s;
    }
    return m;
  }

  // ───── Réglages ─────

  bool get hasPin => pinHash != null;
  bool checkPin(String pin) => pinHash == _hashPin(pin);

  void setPin(String? pin) {
    pinHash = pin == null ? null : _hashPin(pin);
    _changed();
  }

  void setTheme(ThemeMode m) {
    themeMode = m;
    _changed();
  }

  void setReminderDay(int d) {
    reminderDay = d;
    _changed();
  }

  void setCarryOverride(String month, double? v) {
    if (v == null) {
      carryOverrides.remove(month);
    } else {
      carryOverrides[month] = v;
    }
    _changed();
  }

  // ───── Sauvegarde ─────

  String exportBackup() =>
      jsonEncode({..._data(), 'reminderDay': reminderDay});

  bool importBackup(String raw) {
    try {
      final j = jsonDecode(raw.trim());
      if (j is! Map<String, dynamic>) return false;
      if (!j.containsKey('version') || !j.containsKey('livrets')) return false;
      _apply(j);
      if (j['reminderDay'] != null) {
        reminderDay = (j['reminderDay'] as num).toInt();
      }
      _ensureCarryStart();
      _rollover();
      _changed();
      return true;
    } catch (_) {
      return false;
    }
  }

  // ───── Revenus ─────

  void addIncome(String name, double amount, String? month, int day,
      int every, String? start) {
    incomes.add(Income(
        id: _newId(),
        name: name,
        amount: amount,
        month: month,
        day: day,
        every: every,
        start: start));
    if (month != null) _refreshMonth(month);
    _changed();
  }

  void updateIncome(Income i, String name, double amount, String? month,
      int day, int every, String? start) {
    final old = i.month;
    i.name = name;
    i.amount = amount;
    i.month = month;
    i.day = day;
    i.every = every;
    i.start = start;
    if (old != null) _refreshMonth(old);
    if (month != null) _refreshMonth(month);
    _changed();
  }

  void deleteIncome(Income i) {
    final old = i.month;
    incomes.remove(i);
    if (old != null) _refreshMonth(old);
    _changed();
  }

  // ───── Charges fixes ─────

  void addCharge(
      String name, double amount, int day, int every, String? start) {
    charges.add(Charge(
        id: _newId(),
        name: name,
        amount: amount,
        day: day,
        every: every,
        start: start));
    _changed();
  }

  void updateCharge(Charge c, String name, double amount, int day, int every,
      String? start) {
    c.name = name;
    c.amount = amount;
    c.day = day;
    c.every = every;
    c.start = start;
    _changed();
  }

  void deleteCharge(Charge c) {
    charges.remove(c);
    _changed();
  }

  // ───── Dépenses variables ─────

  void addVariable(String date, String category, double amount, String note) {
    variables.add(VarExpense(
        id: _newId(),
        date: date,
        category: category,
        amount: amount,
        note: note));
    _refreshMonth(date.length >= 7 ? date.substring(0, 7) : _nowKey());
    _changed();
  }

  void updateVariable(VarExpense v, String date, String category,
      double amount, String note) {
    v.date = date;
    v.category = category;
    v.amount = amount;
    v.note = note;
    _refreshMonth(v.month);
    _changed();
  }

  void deleteVariable(VarExpense v) {
    final month = v.month;
    variables.remove(v);
    _refreshMonth(month);
    _changed();
  }

  // ───── Crédits ─────

  void addCredit(Credit c) {
    credits.add(c);
    _changed();
  }

  void updateCredit(Credit c, String kind, String name, double total,
      int months, double monthly, String start) {
    c.kind = kind;
    c.name = name;
    c.total = total;
    c.months = months;
    c.monthly = monthly;
    c.start = start;
    _changed();
  }

  void deleteCredit(Credit c) {
    credits.remove(c);
    _changed();
  }

  // ───── Livrets ─────

  void addLivret(String name, double goal, double monthly, double saved,
      String? target) {
    livrets.add(Livret(
      id: _newId(),
      name: name,
      goal: goal,
      monthly: monthly,
      saved: saved,
      target: target,
    ));
    _changed();
  }

  void updateLivret(Livret l, String name, double goal, double monthly,
      double saved, String? target) {
    l.name = name;
    l.goal = goal;
    l.monthly = monthly;
    l.saved = saved;
    l.target = target;
    _changed();
  }

  void deleteLivret(Livret l) {
    livrets.remove(l);
    _changed();
  }

  void addDeposit(Livret l, double amount, String kind) {
    final now = DateTime.now();
    l.history.add(Deposit(
      id: _newId(),
      month: _monthKey(now),
      date: now.toIso8601String(),
      amount: amount,
      kind: kind,
    ));
    l.saved += amount;
    _changed();
  }

  void removeDeposit(Livret l, Deposit d) {
    l.history.remove(d);
    l.saved -= d.amount;
    if (l.saved < 0) l.saved = 0;
    _refreshMonth(d.month);
    _changed();
  }

  void editDeposit(Livret l, Deposit d, double amount) {
    l.saved += amount - d.amount;
    if (l.saved < 0) l.saved = 0;
    d.amount = amount;
    _refreshMonth(d.month);
    _changed();
  }

  /// Retourne le montant versé (0 si rien n'a été fait).
  double validatePayment(Livret l) {
    if (l.validatedThisMonth) return 0;
    final amount = l.nextPayment;
    if (amount <= 0) return 0;
    addDeposit(l, amount, 'mensuel');
    return amount;
  }

  void undoPayment(Livret l) {
    final d = l.monthlyDepositThisMonth;
    if (d != null) removeDeposit(l, d);
  }
}

// ═════════════════════════ Application ═════════════════════════

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await BudgetStore.load();
  runApp(BudgetApp(store: store));
}

class BudgetApp extends StatelessWidget {
  const BudgetApp({super.key, required this.store});
  final BudgetStore store;

  ThemeData _theme(Brightness b) {
    final dark = b == Brightness.dark;
    final base = ColorScheme.fromSeed(
      seedColor: const Color(0xFF1E5AA8),
      brightness: b,
    );
    final scheme = base.copyWith(
      surface: dark ? const Color(0xFF0F1419) : const Color(0xFFF3F5F9),
    );
    final cardColor = dark ? const Color(0xFF182029) : Colors.white;
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w700,
          color: scheme.onSurface,
        ),
      ),
      cardTheme: CardThemeData(
        color: cardColor,
        elevation: 0,
        margin: EdgeInsets.zero,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant.withAlpha(140)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: cardColor,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 68,
        indicatorColor: scheme.primaryContainer,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: cardColor,
        surfaceTintColor: Colors.transparent,
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant.withAlpha(120),
        thickness: 1,
        space: 1,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => MaterialApp(
        title: kAppName,
        debugShowCheckedModeBanner: false,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        themeMode: store.themeMode,
        builder: (context, child) =>
            _LockGate(store: store, child: child ?? const SizedBox.shrink()),
        home: HomePage(store: store),
      ),
    );
  }
}

// ═════════════════════════ Verrouillage par code PIN ═════════════════════════

class _LockGate extends StatefulWidget {
  const _LockGate({required this.store, required this.child});
  final BudgetStore store;
  final Widget child;

  @override
  State<_LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<_LockGate> with WidgetsBindingObserver {
  late bool _locked;

  @override
  void initState() {
    super.initState();
    _locked = widget.store.hasPin;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && widget.store.hasPin) {
      setState(() => _locked = true);
    }
    if (state == AppLifecycleState.resumed) {
      widget.store.refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final showLock = _locked && widget.store.hasPin;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (showLock)
          Positioned.fill(
            child: _LockScreen(
              store: widget.store,
              onUnlock: () => setState(() => _locked = false),
            ),
          ),
      ],
    );
  }
}

class _LockScreen extends StatefulWidget {
  const _LockScreen({required this.store, required this.onUnlock});
  final BudgetStore store;
  final VoidCallback onUnlock;

  @override
  State<_LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<_LockScreen> {
  String? _error;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: PinPad(
            title: 'Saisissez votre code',
            error: _error,
            onCompleted: (v) {
              if (widget.store.checkPin(v)) {
                widget.onUnlock();
              } else {
                setState(() => _error = 'Code incorrect');
              }
            },
          ),
        ),
      ),
    );
  }
}

class PinPad extends StatefulWidget {
  const PinPad({
    super.key,
    required this.title,
    required this.onCompleted,
    this.subtitle,
    this.error,
  });
  final String title;
  final String? subtitle;
  final String? error;
  final void Function(String pin) onCompleted;

  @override
  State<PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<PinPad> {
  String _value = '';

  void _tap(String d) {
    if (_value.length >= 4) return;
    setState(() => _value += d);
    if (_value.length == 4) {
      final v = _value;
      Future.delayed(const Duration(milliseconds: 150), () {
        if (!mounted) return;
        setState(() => _value = '');
        widget.onCompleted(v);
      });
    }
  }

  void _back() {
    if (_value.isEmpty || _value.length >= 4) return;
    setState(() => _value = _value.substring(0, _value.length - 1));
  }

  Widget _key(String label) {
    final tt = Theme.of(context).textTheme;
    if (label.isEmpty) return const SizedBox(width: 76, height: 76);
    final style = FilledButton.styleFrom(
      shape: const CircleBorder(),
      minimumSize: const Size(76, 76),
      padding: EdgeInsets.zero,
    );
    if (label == 'x') {
      return FilledButton.tonal(
        onPressed: _back,
        style: style,
        child: const Icon(Icons.backspace_outlined),
      );
    }
    return FilledButton.tonal(
      onPressed: () => _tap(label),
      style: style,
      child: Text(label, style: tt.headlineSmall),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    const rows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      ['', '0', 'x'],
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.lock_outline, size: 40, color: cs.primary),
        const SizedBox(height: 12),
        Text(widget.title, style: tt.titleLarge),
        const SizedBox(height: 8),
        SizedBox(
          height: 22,
          child: Text(
            widget.error ?? widget.subtitle ?? '',
            style: tt.bodyMedium?.copyWith(
                color: widget.error != null ? cs.error : cs.onSurfaceVariant),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(
            4,
            (i) => Container(
              width: 16,
              height: 16,
              margin: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i < _value.length ? cs.primary : Colors.transparent,
                border: Border.all(color: cs.primary, width: 2),
              ),
            ),
          ),
        ),
        const SizedBox(height: 28),
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final k in r)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: _key(k),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

enum PinMode { setup, change, remove }

class PinFlowPage extends StatefulWidget {
  const PinFlowPage({super.key, required this.store, required this.mode});
  final BudgetStore store;
  final PinMode mode;

  @override
  State<PinFlowPage> createState() => _PinFlowPageState();
}

class _PinFlowPageState extends State<PinFlowPage> {
  late int _step; // 0 = ancien code, 1 = nouveau code, 2 = confirmation
  String _first = '';
  String? _error;

  @override
  void initState() {
    super.initState();
    _step = widget.mode == PinMode.setup ? 1 : 0;
  }

  String get _title {
    switch (_step) {
      case 0:
        return 'Saisissez votre code actuel';
      case 1:
        return 'Choisissez un nouveau code';
      default:
        return 'Confirmez le code';
    }
  }

  void _onCompleted(String v) {
    if (_step == 0) {
      if (widget.store.checkPin(v)) {
        if (widget.mode == PinMode.remove) {
          widget.store.setPin(null);
          Navigator.of(context).pop(true);
        } else {
          setState(() {
            _step = 1;
            _error = null;
          });
        }
      } else {
        setState(() => _error = 'Code incorrect');
      }
    } else if (_step == 1) {
      setState(() {
        _first = v;
        _step = 2;
        _error = null;
      });
    } else {
      if (v == _first) {
        widget.store.setPin(v);
        Navigator.of(context).pop(true);
      } else {
        setState(() {
          _step = 1;
          _error = 'Les codes ne correspondent pas';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Code PIN')),
      body: SafeArea(
        child: Center(
          child: PinPad(
            title: _title,
            subtitle: _step == 1 ? '4 chiffres' : null,
            error: _error,
            onCompleted: _onCompleted,
          ),
        ),
      ),
    );
  }
}

// ═════════════════════════ Outils d'interface ═════════════════════════

Future<void> _sheet(BuildContext context, Widget child) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => child,
  );
}

Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required String message,
  String action = 'Supprimer',
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler')),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
      ],
    ),
  );
  return ok == true;
}

Widget _moneyField(
  TextEditingController c,
  String label, {
  bool required = false,
  bool autofocus = false,
  bool last = false,
  String? helper,
  VoidCallback? onSubmit,
  VoidCallback? onChanged,
}) {
  return Padding(
    padding: const EdgeInsets.only(top: 12),
    child: TextFormField(
      controller: c,
      autofocus: autofocus,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textInputAction: last ? TextInputAction.done : TextInputAction.next,
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\s]')),
      ],
      decoration:
          InputDecoration(labelText: label, suffixText: '€', helperText: helper),
      validator: required
          ? (v) => _parse(v ?? '') > 0 ? null : 'Saisissez un montant'
          : null,
      onChanged: onChanged == null ? null : (_) => onChanged(),
      onFieldSubmitted: last && onSubmit != null ? (_) => onSubmit() : null,
    ),
  );
}

Widget _kv(BuildContext context, String label, String value,
    {bool bold = false, Color? color}) {
  final tt = Theme.of(context).textTheme;
  final style = _tnum(tt.bodyLarge).copyWith(
    color: color,
    fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
  );
  return Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Row(
      children: [
        Expanded(child: Text(label, style: style)),
        Text(value, style: style),
      ],
    ),
  );
}

class _AmountDialog extends StatefulWidget {
  const _AmountDialog({required this.title, required this.initial});
  final String title;
  final double initial;

  @override
  State<_AmountDialog> createState() => _AmountDialogState();
}

class _AmountDialogState extends State<_AmountDialog> {
  late final TextEditingController _c;
  String? _error;

  @override
  void initState() {
    super.initState();
    _c = TextEditingController(text: _num(widget.initial));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _ok() {
    final v = _parse(_c.text);
    if (v <= 0) {
      setState(() => _error = 'Saisissez un montant');
      return;
    }
    Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _c,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\s]')),
        ],
        decoration: InputDecoration(
            labelText: 'Montant', suffixText: '€', errorText: _error),
        onSubmitted: (_) => _ok(),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annuler')),
        FilledButton(onPressed: _ok, child: const Text('Valider')),
      ],
    );
  }
}

Future<double?> _askAmount(BuildContext context,
    {required String title, double initial = 0}) {
  return showDialog<double>(
    context: context,
    builder: (_) => _AmountDialog(title: title, initial: initial),
  );
}

class _IconBadge extends StatelessWidget {
  const _IconBadge({required this.icon, required this.color});
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: color.withAlpha(34),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, color: color, size: 22),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.icon,
    required this.color,
    required this.title,
    this.subtitle,
    this.amount,
    this.onTap,
    this.onDelete,
    this.dimmed = false,
  });
  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;
  final String? amount;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;

  /// Élément pas concerné ce mois-ci (paiement périodique).
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tile = ListTile(
      contentPadding: const EdgeInsets.fromLTRB(16, 2, 8, 2),
      leading: _IconBadge(icon: icon, color: color),
      title: Text(title,
          style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (amount != null)
            Text(amount!,
                style: _tnum(tt.titleSmall).copyWith(
                    fontWeight: FontWeight.w700,
                    color: dimmed ? cs.onSurfaceVariant : null)),
          if (onDelete != null)
            IconButton(
              tooltip: 'Supprimer',
              icon: const Icon(Icons.delete_outline),
              onPressed: onDelete,
            )
          else
            const SizedBox(width: 8),
        ],
      ),
      onTap: onTap,
    );
    return dimmed ? Opacity(opacity: 0.6, child: tile) : tile;
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
  });
  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style:
                        tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                if (subtitle != null)
                  Text(subtitle!,
                      style: _tnum(tt.bodySmall)
                          .copyWith(color: cs.onSurfaceVariant)),
              ],
            ),
          ),
          if (actionLabel != null)
            FilledButton.tonalIcon(
              onPressed: onAction,
              icon: const Icon(Icons.add, size: 18),
              label: Text(actionLabel!),
            ),
        ],
      ),
    );
  }
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(icon, size: 40, color: cs.primary),
            const SizedBox(height: 12),
            Text(text,
                textAlign: TextAlign.center,
                style: tt.bodyLarge?.copyWith(color: cs.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

class _Seg {
  const _Seg(this.color, this.label, this.value);
  final Color color;
  final String label;
  final double value;
}

/// Barre empilée proportionnelle.
Widget _stackedBar(List<_Seg> segs, double base, {double height = 14}) {
  final shown = segs.where((s) => s.value > 0.004).toList();
  return ClipRRect(
    borderRadius: BorderRadius.circular(8),
    child: SizedBox(
      height: height,
      child: Row(
        children: [
          for (final s in shown)
            Expanded(
              flex: (s.value / base * 1000).round().clamp(1, 1000).toInt(),
              child: Container(color: s.color),
            ),
        ],
      ),
    ),
  );
}

class _LegendRow extends StatelessWidget {
  const _LegendRow({
    required this.color,
    required this.label,
    required this.value,
    this.percent = '',
    this.bold = false,
  });
  final Color color;
  final String label;
  final String value;
  final String percent;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final w = bold ? FontWeight.w700 : FontWeight.w500;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Expanded(
              child: Text(label,
                  style: tt.bodyMedium?.copyWith(fontWeight: w))),
          Text(value, style: _tnum(tt.bodyMedium).copyWith(fontWeight: w)),
          SizedBox(
            width: 52,
            child: Text(percent,
                textAlign: TextAlign.right,
                style: _tnum(tt.bodySmall)
                    .copyWith(color: cs.onSurfaceVariant)),
          ),
        ],
      ),
    );
  }
}

// ═════════════════════════ Page d'accueil ═════════════════════════

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.store});
  final BudgetStore store;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _tab = 0;
  String? _varMonth;

  BudgetStore get store => widget.store;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    const titles = ['Synthèse', 'Dépenses', 'Crédits', 'Livrets', 'Historique'];
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        Widget body;
        Widget? fab;
        switch (_tab) {
          case 0:
            body = _BudgetTab(
                store: store, onOpenLivrets: () => setState(() => _tab = 3));
            break;
          case 1:
            body = _VariablesTab(
              store: store,
              month: _varMonth ?? _nowKey(),
              onMonth: (m) => setState(() => _varMonth = m),
            );
            fab = FloatingActionButton.extended(
              onPressed: () =>
                  _sheet(context, VarForm(store: store, month: _varMonth)),
              icon: const Icon(Icons.add),
              label: const Text('Nouvelle dépense'),
            );
            break;
          case 2:
            body = _CreditsTab(store: store);
            fab = FloatingActionButton.extended(
              onPressed: () => _sheet(context, CreditForm(store: store)),
              icon: const Icon(Icons.add),
              label: const Text('Nouveau crédit'),
            );
            break;
          case 3:
            body = _LivretsTab(store: store);
            fab = FloatingActionButton.extended(
              onPressed: () => _sheet(context, _LivretForm(store: store)),
              icon: const Icon(Icons.add),
              label: const Text('Nouveau livret'),
            );
            break;
          default:
            body = _HistoryTab(store: store);
        }
        return Scaffold(
          appBar: AppBar(
            title: Text(titles[_tab]),
            actions: [
              IconButton(
                tooltip: dark ? 'Mode clair' : 'Mode sombre',
                icon: Icon(
                    dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
                onPressed: () =>
                    store.setTheme(dark ? ThemeMode.light : ThemeMode.dark),
              ),
              IconButton(
                tooltip: 'Réglages',
                icon: const Icon(Icons.settings_outlined),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                      builder: (_) => SettingsPage(store: store)),
                ),
              ),
            ],
          ),
          body: body,
          floatingActionButton: fab,
          bottomNavigationBar: NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: (i) => setState(() => _tab = i),
            destinations: const [
              NavigationDestination(
                  icon: Icon(Icons.account_balance_wallet_outlined),
                  selectedIcon: Icon(Icons.account_balance_wallet),
                  label: 'Budget'),
              NavigationDestination(
                  icon: Icon(Icons.shopping_cart_outlined),
                  selectedIcon: Icon(Icons.shopping_cart),
                  label: 'Dépenses'),
              NavigationDestination(
                  icon: Icon(Icons.credit_card_outlined),
                  selectedIcon: Icon(Icons.credit_card),
                  label: 'Crédits'),
              NavigationDestination(
                  icon: Icon(Icons.savings_outlined),
                  selectedIcon: Icon(Icons.savings),
                  label: 'Livrets'),
              NavigationDestination(
                  icon: Icon(Icons.bar_chart_outlined),
                  selectedIcon: Icon(Icons.bar_chart),
                  label: 'Historique'),
            ],
          ),
        );
      },
    );
  }
}

// ═════════════════════════ Synthèse : solde disponible ═════════════════════════

class _CarryResult {
  const _CarryResult.amount(double v)
      : value = v,
        reset = false;
  const _CarryResult.auto()
      : value = null,
        reset = true;
  final double? value;
  final bool reset;
}

class _CarryDialog extends StatefulWidget {
  const _CarryDialog({required this.initial, required this.hasOverride});
  final double initial;
  final bool hasOverride;

  @override
  State<_CarryDialog> createState() => _CarryDialogState();
}

class _CarryDialogState extends State<_CarryDialog> {
  late final TextEditingController _c;
  String? _error;

  @override
  void initState() {
    super.initState();
    _c = TextEditingController(
        text: widget.initial.abs() < 0.005 ? '' : _num(widget.initial));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _ok() {
    final t = _c.text.replaceAll(RegExp(r'\s'), '').replaceAll(',', '.');
    final v = t.isEmpty ? 0.0 : double.tryParse(t);
    if (v == null) {
      setState(() => _error = 'Montant invalide');
      return;
    }
    Navigator.pop(context, _CarryResult.amount(v));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Report du mois précédent'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Argent qui reste du mois précédent. Le montant peut être négatif. Par défaut, il est calculé automatiquement.',
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _c,
            autofocus: true,
            keyboardType:
                const TextInputType.numberWithOptions(decimal: true, signed: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\s-]')),
            ],
            decoration: InputDecoration(
                labelText: 'Report', suffixText: '€', errorText: _error),
            onSubmitted: (_) => _ok(),
          ),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annuler')),
        if (widget.hasOverride)
          TextButton(
              onPressed: () => Navigator.pop(context, const _CarryResult.auto()),
              child: const Text('Calcul auto')),
        FilledButton(onPressed: _ok, child: const Text('Valider')),
      ],
    );
  }
}

class _BalanceHero extends StatelessWidget {
  const _BalanceHero({required this.store});
  final BudgetStore store;

  Future<void> _editCarry(BuildContext context) async {
    final res = await showDialog<_CarryResult>(
      context: context,
      builder: (_) => _CarryDialog(
          initial: store.carryInThisMonth, hasOverride: store.hasCarryOverride),
    );
    if (res == null) return;
    store.setCarryOverride(_nowKey(), res.reset ? null : res.value);
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final balance = store.balance;
    final carry = store.carryInThisMonth;
    final negative = balance < -0.004;
    final waiting = negative && store.incomeThisMonth <= 0.004;
    final alarm = negative && !waiting;
    final now = DateTime.now();
    final daysLeft = DateTime(now.year, now.month + 1, 0).day - now.day + 1;
    final disposable = balance - store.plannedSavings;
    final white70 = Colors.white.withAlpha(185);

    Widget stat(String label, String value, {VoidCallback? onTap}) => Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(label,
                            overflow: TextOverflow.ellipsis,
                            style: tt.bodySmall?.copyWith(color: white70)),
                      ),
                      if (onTap != null) ...[
                        const SizedBox(width: 4),
                        Icon(Icons.edit_outlined, size: 12, color: white70),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(value,
                        style: _tnum(tt.titleSmall).copyWith(
                            color: Colors.white, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
            ),
          ),
        );

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: alarm
              ? const [Color(0xFF7F1D1D), Color(0xFFB91C1C)]
              : const [Color(0xFF0B2A4A), Color(0xFF1D5C9E)],
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _monthLabel(_nowKey()).toUpperCase(),
                  style: tt.labelMedium
                      ?.copyWith(color: white70, letterSpacing: 1.2),
                ),
              ),
              Icon(Icons.account_balance_wallet_outlined, color: white70),
            ],
          ),
          const SizedBox(height: 14),
          Text('Solde disponible',
              style: tt.titleMedium?.copyWith(color: white70)),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              _eur(balance),
              style: _tnum(tt.displaySmall).copyWith(
                  color: Colors.white, fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              stat('Report', _eur(carry), onTap: () => _editCarry(context)),
              const SizedBox(width: 8),
              stat('Revenus', _eur(store.incomeThisMonth)),
              const SizedBox(width: 8),
              stat('Sorties', _eur(store.outflowThisMonth)),
            ],
          ),
          if (!negative && disposable > 0.004) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white.withAlpha(30),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(Icons.today_outlined, size: 18, color: white70),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('Disponible par jour',
                        style: tt.bodyMedium?.copyWith(color: white70)),
                  ),
                  Text('≈ ${_eur(disposable / daysLeft)}',
                      style: _tnum(tt.titleSmall).copyWith(
                          color: Colors.white, fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          ],
          if (waiting) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Icon(Icons.hourglass_top_outlined, size: 18, color: white70),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('En attente de vos revenus du mois.',
                      style: tt.bodyMedium?.copyWith(color: white70)),
                ),
              ],
            ),
          ],
          if (alarm) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                const Icon(Icons.warning_amber_rounded,
                    color: Colors.white, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Vos sorties dépassent vos revenus et votre report.',
                      style: tt.bodyMedium?.copyWith(color: Colors.white)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _RepartitionCard extends StatelessWidget {
  const _RepartitionCard({
    required this.income,
    required this.fixed,
    required this.variable,
    required this.credits,
    required this.saved,
    this.carry = 0,
    this.title = 'Répartition du mois',
  });
  final double income;
  final double fixed;
  final double variable;
  final double credits;
  final double saved;
  final double carry;
  final String title;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final outflow = fixed + variable + credits + saved;
    final resources = income + carry;
    final balance = resources - outflow;
    final base = resources > outflow ? resources : outflow;
    final pb = resources > 0 ? resources : income;

    final segs = <_Seg>[
      _Seg(_cFixed, 'Charges fixes', fixed),
      _Seg(_cVar, 'Dépenses variables', variable),
      _Seg(_cCredit, 'Crédits', credits),
      _Seg(_cSave, 'Épargne versée', saved),
      if (balance > 0.004) _Seg(cs.outlineVariant, 'Solde disponible', balance),
    ];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 14),
            if (base <= 0)
              Text('Ajoutez vos revenus et vos dépenses pour voir la répartition.',
                  style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant))
            else ...[
              _stackedBar(segs, base),
              const SizedBox(height: 12),
              if (carry.abs() > 0.004)
                _LegendRow(
                    color: cs.outline,
                    label: 'Report du mois précédent',
                    value: _eur(carry)),
              _LegendRow(
                  color: _cIncome,
                  label: 'Revenus',
                  value: _eur(income),
                  bold: true),
              const Divider(height: 8),
              _LegendRow(
                  color: _cFixed,
                  label: 'Charges fixes',
                  value: _eur(fixed),
                  percent: _pct(fixed, pb)),
              _LegendRow(
                  color: _cVar,
                  label: 'Dépenses variables',
                  value: _eur(variable),
                  percent: _pct(variable, pb)),
              _LegendRow(
                  color: _cCredit,
                  label: 'Crédits',
                  value: _eur(credits),
                  percent: _pct(credits, pb)),
              _LegendRow(
                  color: _cSave,
                  label: 'Épargne versée',
                  value: _eur(saved),
                  percent: _pct(saved, pb)),
              const Divider(height: 8),
              _LegendRow(
                  color: balance < -0.004 ? _cOut : cs.primary,
                  label: 'Solde disponible',
                  value: _eur(balance),
                  percent: _pct(balance, pb),
                  bold: true),
            ],
          ],
        ),
      ),
    );
  }
}

/// Bandeau compact « solde disponible » affiché dans les autres onglets.
class _SoldeBar extends StatelessWidget {
  const _SoldeBar({required this.store});
  final BudgetStore store;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final b = store.balance;
    final neg = b < -0.004;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(Icons.account_balance_wallet_outlined, color: cs.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Text('Solde disponible',
                  style: tt.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
            ),
            Text(_eur(b),
                style: _tnum(tt.titleMedium).copyWith(
                    fontWeight: FontWeight.w800,
                    color: neg ? cs.error : cs.primary)),
          ],
        ),
      ),
    );
  }
}

// ═════════════════════════ Onglet Budget ═════════════════════════

class _BudgetTab extends StatelessWidget {
  const _BudgetTab({required this.store, required this.onOpenLivrets});
  final BudgetStore store;
  final VoidCallback onOpenLivrets;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final incomes = store.incomesVisible;
    final charges = store.sortedCharges;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        if (store.needsReminder) ...[
          Card(
            color: cs.tertiaryContainer,
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16),
              leading: Icon(Icons.notifications_active_outlined,
                  color: cs.onTertiaryContainer),
              title: Text('Versements du mois à valider',
                  style: tt.titleSmall?.copyWith(
                      color: cs.onTertiaryContainer,
                      fontWeight: FontWeight.w700)),
              subtitle: Text(
                  '${store.pendingPaymentsCount} livret(s) en attente. Touchez pour ouvrir.',
                  style: tt.bodyMedium?.copyWith(color: cs.onTertiaryContainer)),
              onTap: onOpenLivrets,
            ),
          ),
          const SizedBox(height: 16),
        ],
        _BalanceHero(store: store),
        const SizedBox(height: 16),
        _RepartitionCard(
          income: store.incomeThisMonth,
          fixed: store.totalCharges,
          variable: store.variableThisMonth,
          credits: store.creditsThisMonth,
          saved: store.depositsThisMonth,
          carry: store.carryInThisMonth,
        ),
        const SizedBox(height: 28),

        // ───── Revenus ─────
        _SectionHeader(
          title: 'Revenus',
          subtitle: 'Revenus du mois : ${_eur(store.incomeThisMonth)}',
          actionLabel: 'Ajouter',
          onAction: () => _sheet(context, _IncomeForm(store: store)),
        ),
        if (incomes.isEmpty)
          const _EmptyCard(
            icon: Icons.trending_up,
            text:
                'Aucun revenu.\nAjoutez votre salaire, une prime, des allocations…',
          )
        else
          _Group(
            children: [
              for (final i in incomes)
                _Tile(
                  icon: Icons.trending_up,
                  color: _cIncome,
                  title: i.name,
                  subtitle: _incomeSubtitle(i),
                  dimmed: i.month == null && !i.dueIn(_nowKey()),
                  amount: _eur(i.amount),
                  onTap: () =>
                      _sheet(context, _IncomeForm(store: store, income: i)),
                  onDelete: () => store.deleteIncome(i),
                ),
            ],
          ),
        Padding(
          padding: const EdgeInsets.only(top: 8, left: 4, right: 4),
          child: Text(
            'Un revenu reçu reste affiché pendant 40 jours. Il est compté dans son mois de réception et ce qui reste est reporté automatiquement sur le mois suivant.',
            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
        ),
        const SizedBox(height: 28),

        // ───── Charges fixes ─────
        _SectionHeader(
          title: 'Charges fixes',
          subtitle: store.hasDatedCharges
              ? 'Ce mois-ci : ${_eur(store.totalCharges)} · encore à venir : ${_eur(store.chargesStillToCome)}'
              : 'Ce mois-ci : ${_eur(store.totalCharges)}',
          actionLabel: 'Ajouter',
          onAction: () => _sheet(context, _ChargeForm(store: store)),
        ),
        if (charges.isEmpty)
          const _EmptyCard(
            icon: Icons.receipt_long_outlined,
            text:
                'Aucune charge fixe pour le moment.\nAjoutez votre loyer, abonnements, assurances…',
          )
        else
          _Group(
            children: [
              for (final c in charges)
                _Tile(
                  icon: Icons.receipt_long_outlined,
                  color: _cFixed,
                  title: c.name,
                  subtitle: _chargeSubtitle(c),
                  dimmed: !c.dueIn(_nowKey()),
                  amount: _eur(c.amount),
                  onTap: () =>
                      _sheet(context, _ChargeForm(store: store, charge: c)),
                  onDelete: () => store.deleteCharge(c),
                ),
            ],
          ),
        const SizedBox(height: 28),
        Center(
          child: Text('$kAppName · v$kVersion · $kCreator',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
        ),
      ],
    );
  }
}

// ═════════════════════════ Onglet Dépenses variables ═════════════════════════

class _VariablesTab extends StatelessWidget {
  const _VariablesTab({
    required this.store,
    required this.month,
    required this.onMonth,
  });
  final BudgetStore store;
  final String month;
  final void Function(String month) onMonth;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final months = store.monthsWithData();
    final idx = months.indexOf(month);
    final earlier = idx > 0 ? months[idx - 1] : null;
    final later = (idx >= 0 && idx < months.length - 1) ? months[idx + 1] : null;
    final isCurrent = month == _nowKey();
    final list = store.variablesOf(month);
    final total = store.variableTotalOf(month);
    final byCat = store.variableByCategory(month);
    final cats = byCat.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final days = <String, List<VarExpense>>{};
    for (final v in list) {
      days.putIfAbsent(v.date, () => []).add(v);
    }
    final dayKeys = days.keys.toList()..sort((a, b) => b.compareTo(a));

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
      children: [
        _SoldeBar(store: store),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Mois précédent',
                  icon: const Icon(Icons.chevron_left),
                  onPressed: earlier == null ? null : () => onMonth(earlier),
                ),
                Expanded(
                  child: Text(
                    isCurrent
                        ? '${_monthLabel(month)} (en cours)'
                        : _monthLabel(month),
                    textAlign: TextAlign.center,
                    style:
                        tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  tooltip: 'Mois suivant',
                  icon: const Icon(Icons.chevron_right),
                  onPressed: later == null ? null : () => onMonth(later),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Dépenses variables · ${_monthLabelLower(month)}',
                    style:
                        tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(_eur(total),
                      style: _tnum(tt.headlineMedium)
                          .copyWith(fontWeight: FontWeight.w800)),
                ),
                if (cats.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  _stackedBar([
                    for (final e in cats) _Seg(_varColor(e.key), e.key, e.value),
                  ], total),
                  const SizedBox(height: 10),
                  for (final e in cats)
                    _LegendRow(
                      color: _varColor(e.key),
                      label: e.key,
                      value: _eur(e.value),
                      percent: _pct(e.value, total),
                    ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text('Ajout rapide',
            style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in _varCategories)
              ActionChip(
                avatar: Icon(_varIcon(c), size: 18, color: _varColor(c)),
                label: Text(c),
                onPressed: () => _sheet(
                    context, VarForm(store: store, category: c, month: month)),
              ),
          ],
        ),
        const SizedBox(height: 24),
        if (list.isEmpty)
          const _EmptyCard(
            icon: Icons.shopping_cart_outlined,
            text:
                'Aucune dépense ce mois-ci.\nNotez vos courses, carburant, factures, assurances…',
          )
        else
          for (final k in dayKeys) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 8, left: 4),
              child: Text(_dayLabel(k),
                  style: tt.labelLarge?.copyWith(color: cs.onSurfaceVariant)),
            ),
            _Group(
              children: [
                for (final v in days[k]!)
                  _Tile(
                    icon: _varIcon(v.category),
                    color: _varColor(v.category),
                    title: v.note.isEmpty ? v.category : v.note,
                    subtitle: v.note.isEmpty ? null : v.category,
                    amount: '- ${_eur(v.amount)}',
                    onTap: () =>
                        _sheet(context, VarForm(store: store, expense: v)),
                  ),
              ],
            ),
            const SizedBox(height: 16),
          ],
      ],
    );
  }
}

class VarForm extends StatefulWidget {
  const VarForm({
    super.key,
    required this.store,
    this.expense,
    this.category,
    this.month,
  });
  final BudgetStore store;
  final VarExpense? expense;
  final String? category;
  final String? month;

  @override
  State<VarForm> createState() => _VarFormState();
}

class _VarFormState extends State<VarForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amount;
  late final TextEditingController _note;
  late String _category;
  late String _month;
  late int _day;

  @override
  void initState() {
    super.initState();
    final e = widget.expense;
    _amount = TextEditingController(text: _num(e?.amount ?? 0));
    _note = TextEditingController(text: e?.note ?? '');
    _category = e?.category ?? widget.category ?? _varCategories.first;
    if (e != null) {
      _month = e.month;
      _day = e.date.length >= 10 ? (int.tryParse(e.date.substring(8, 10)) ?? 1) : 1;
    } else {
      _month = widget.month ?? _nowKey();
      _day = _month == _nowKey() ? DateTime.now().day : 1;
    }
    final max = _daysInMonth(_month);
    if (_day > max) _day = max;
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    final date = _dayKey(DateTime(_keyYear(_month), _keyMonth(_month), _day));
    final amount = _parse(_amount.text);
    final note = _note.text.trim();
    final e = widget.expense;
    if (e == null) {
      widget.store.addVariable(date, _category, amount, note);
    } else {
      widget.store.updateVariable(e, date, _category, amount, note);
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final isNew = widget.expense == null;
    final maxDay = _daysInMonth(_month);
    final options = _varOptions[_category];
    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(isNew ? 'Nouvelle dépense' : 'Modifier la dépense',
                  style: tt.titleLarge),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in _varCategories)
                    ChoiceChip(
                      avatar: Icon(_varIcon(c), size: 18, color: _varColor(c)),
                      label: Text(c),
                      selected: _category == c,
                      onSelected: (_) => setState(() {
                        if (_category != c) {
                          _category = c;
                          _note.clear();
                        }
                      }),
                    ),
                ],
              ),
              _moneyField(_amount, 'Montant', required: true, autofocus: isNew),
              if (options != null)
                _PickField(
                  key: ValueKey('pick_$_category'),
                  controller: _note,
                  label: 'Détail ($_category)',
                  title: _category,
                  options: options,
                  helper: 'Touchez pour choisir dans la liste',
                )
              else
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: TextFormField(
                    controller: _note,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                        labelText: 'Note (facultatif)'),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: InputDecorator(
                  decoration: InputDecoration(
                      labelText: 'Jour · ${_monthLabelLower(_month)}'),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<int>(
                      isExpanded: true,
                      value: _day,
                      items: [
                        for (var d = 1; d <= maxDay; d++)
                          DropdownMenuItem<int>(value: d, child: Text('$d')),
                      ],
                      onChanged: (v) => setState(() => _day = v ?? _day),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _save,
                style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
                child: Text(isNew ? 'Ajouter' : 'Enregistrer'),
              ),
              if (!isNew) ...[
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () {
                    widget.store.deleteVariable(widget.expense!);
                    Navigator.pop(context);
                  },
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Supprimer la dépense'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ═════════════════════════ Onglet Crédits ═════════════════════════

class _CreditsTab extends StatelessWidget {
  const _CreditsTab({required this.store});
  final BudgetStore store;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final now = _nowKey();
    final next = _addMonths(now, 1);
    final credits = store.sortedCredits;
    final end = store.lastCreditEnd;

    final upcoming = [for (var i = 1; i <= 6; i++) _addMonths(now, i)];
    final amounts = upcoming.map((m) => store.creditsDueIn(m)).toList();
    var maxAmount = 0.0;
    for (final a in amounts) {
      if (a > maxAmount) maxAmount = a;
    }

    Widget stat(String label, String value, {Color? color}) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(value,
                    style: _tnum(tt.titleMedium).copyWith(
                        fontWeight: FontWeight.w800, color: color)),
              ),
            ],
          ),
        );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
      children: [
        _SoldeBar(store: store),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Vue d’ensemble',
                    style:
                        tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 14),
                Row(
                  children: [
                    stat('Ce mois-ci', _eur(store.creditsThisMonth),
                        color: _cCredit),
                    stat('Mois prochain', _eur(store.creditsDueIn(next))),
                    stat('Reste à rembourser', _eur(store.totalCreditLeft)),
                  ],
                ),
                if (end != null) ...[
                  const SizedBox(height: 12),
                  Text('Dernier crédit terminé en ${_monthLabelLower(end)}',
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                ],
                const SizedBox(height: 4),
                Text('« Reste à rembourser » exclut la mensualité du mois en cours.',
                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
              ],
            ),
          ),
        ),
        if (credits.isNotEmpty) ...[
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Mensualités à venir',
                      style: tt.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 10),
                  for (var i = 0; i < upcoming.length; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 76,
                            child: Text(
                                '${_monthShort[_keyMonth(upcoming[i]) - 1]} ${_keyYear(upcoming[i])}',
                                style: tt.bodyMedium),
                          ),
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: LinearProgressIndicator(
                                value:
                                    maxAmount > 0 ? amounts[i] / maxAmount : 0,
                                minHeight: 10,
                                color: _cCredit,
                                backgroundColor: cs.surfaceContainerHighest,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 92,
                            child: Text(_eur(amounts[i]),
                                textAlign: TextAlign.right,
                                style: _tnum(tt.bodyMedium)
                                    .copyWith(fontWeight: FontWeight.w600)),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 24),
        if (credits.isEmpty)
          const _EmptyCard(
            icon: Icons.credit_card_outlined,
            text:
                'Aucun crédit.\nAjoutez un paiement en plusieurs fois, un crédit perso, auto ou immobilier.',
          )
        else
          for (final c in credits)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: _CreditCard(store: store, credit: c),
            ),
      ],
    );
  }
}

class _CreditCard extends StatelessWidget {
  const _CreditCard({required this.store, required this.credit});
  final BudgetStore store;
  final Credit credit;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final c = credit;
    final now = _nowKey();
    final finished = c.finished(now);
    final idx = c.indexIn(now);
    final progress = c.months > 0 ? idx / c.months : 0.0;
    final status = finished
        ? 'Terminé'
        : c.notStarted(now)
            ? 'Débute en ${_monthLabelLower(c.start)}'
            : 'Mensualité $idx / ${c.months}';

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 4, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _IconBadge(
                    icon: _creditKindIcon(c.kind),
                    color: finished ? cs.outline : _cCredit),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(c.name,
                          style: tt.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      Text(_creditKindLabel(c.kind),
                          style: tt.bodySmall
                              ?.copyWith(color: cs.onSurfaceVariant)),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  onSelected: (v) async {
                    if (v == 'edit') {
                      _sheet(context, CreditForm(store: store, credit: c));
                    } else {
                      final ok = await _confirm(
                        context,
                        title: 'Supprimer ce crédit ?',
                        message: '« ${c.name} » sera définitivement supprimé.',
                      );
                      if (ok) store.deleteCredit(c);
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                        value: 'edit',
                        child: ListTile(
                            leading: Icon(Icons.edit_outlined),
                            title: Text('Modifier'))),
                    PopupMenuItem(
                        value: 'delete',
                        child: ListTile(
                            leading: Icon(Icons.delete_outline),
                            title: Text('Supprimer'))),
                  ],
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 12, top: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: progress.clamp(0.0, 1.0).toDouble(),
                      minHeight: 12,
                      color: finished ? cs.outline : _cCredit,
                      backgroundColor: cs.surfaceContainerHighest,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(status,
                      style: tt.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: finished ? cs.onSurfaceVariant : _cCredit)),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(child: _Stat('Mensualité', _eur(c.monthly))),
                      Expanded(
                          child: _Stat('Montant total', _eur(c.total))),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _Stat(
                          'Reste à payer',
                          finished ? _eur(0) : _eur(c.remainingAfter(now)),
                          highlight: true,
                        ),
                      ),
                      Expanded(
                        child: _Stat(
                          'Dernière échéance',
                          _monthLabelLower(c.endMonth),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class CreditForm extends StatefulWidget {
  const CreditForm({super.key, required this.store, this.credit});
  final BudgetStore store;
  final Credit? credit;

  @override
  State<CreditForm> createState() => _CreditFormState();
}

class _CreditFormState extends State<CreditForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _total;
  late final TextEditingController _monthsCtl;
  late final TextEditingController _monthlyCtl;
  late String _kind;
  late int _fois;
  late int _sMonth;
  late int _sYear;

  @override
  void initState() {
    super.initState();
    final c = widget.credit;
    _name = TextEditingController(text: c?.name ?? '');
    _total = TextEditingController(text: _num(c?.total ?? 0));
    _kind = c?.kind ?? 'fois';
    _fois = (c != null && c.kind == 'fois') ? c.months.clamp(2, 10).toInt() : 3;
    _monthsCtl = TextEditingController(
        text: (c != null && c.kind != 'fois') ? '${c.months}' : '12');
    var monthlyText = '';
    if (c != null && c.months > 0) {
      final auto = (c.total / c.months * 100).round() / 100;
      if ((c.monthly - auto).abs() > 0.011) monthlyText = _num(c.monthly);
    }
    _monthlyCtl = TextEditingController(text: monthlyText);
    final start = c?.start ?? _nowKey();
    _sMonth = _keyMonth(start);
    _sYear = _keyYear(start);
  }

  @override
  void dispose() {
    _name.dispose();
    _total.dispose();
    _monthsCtl.dispose();
    _monthlyCtl.dispose();
    super.dispose();
  }

  int get _curMonths =>
      _kind == 'fois' ? _fois : (int.tryParse(_monthsCtl.text.trim()) ?? 0);

  double get _autoMonthly {
    final m = _curMonths;
    if (m <= 0) return 0;
    return (_parse(_total.text) / m * 100).round() / 100;
  }

  double get _finalMonthly {
    final o = _parse(_monthlyCtl.text);
    return o > 0 ? o : _autoMonthly;
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    final total = _parse(_total.text);
    final months = _curMonths;
    final start = _keyOf(_sYear, _sMonth);
    final c = widget.credit;
    if (c == null) {
      widget.store.addCredit(Credit(
        id: _newId(),
        kind: _kind,
        name: _name.text.trim(),
        total: total,
        months: months,
        monthly: _finalMonthly,
        start: start,
      ));
    } else {
      widget.store.updateCredit(
          c, _kind, _name.text.trim(), total, months, _finalMonthly, start);
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final isNew = widget.credit == null;
    final nowYear = DateTime.now().year;
    final firstYear = _sYear < nowYear - 1 ? _sYear : nowYear - 1;
    final lastYear = _sYear > nowYear + 3 ? _sYear : nowYear + 3;
    final years = [for (var y = firstYear; y <= lastYear; y++) y];
    final months = _curMonths;
    final end = months > 0 ? _addMonths(_keyOf(_sYear, _sMonth), months - 1) : null;

    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(isNew ? 'Nouveau crédit' : 'Modifier le crédit',
                  style: tt.titleLarge),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final k in _creditKinds)
                    ChoiceChip(
                      avatar: Icon(_creditKindIcon(k), size: 18),
                      label: Text(_creditKindLabel(k)),
                      selected: _kind == k,
                      onSelected: (_) => setState(() => _kind = k),
                    ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: TextFormField(
                  controller: _name,
                  autofocus: isNew,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                      labelText: 'Nom (ex. Canapé, Voiture, Maison)'),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Saisissez un nom'
                      : null,
                ),
              ),
              _moneyField(_total, 'Montant total à rembourser',
                  required: true, onChanged: () => setState(() {})),
              const SizedBox(height: 12),
              if (_kind == 'fois') ...[
                Row(
                  children: [
                    Expanded(
                      child: Text('Nombre de paiements',
                          style: tt.bodyLarge),
                    ),
                    Text('$_fois fois',
                        style: tt.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700, color: cs.primary)),
                  ],
                ),
                Slider(
                  min: 2,
                  max: 10,
                  divisions: 8,
                  value: _fois.toDouble(),
                  label: '$_fois fois',
                  onChanged: (v) => setState(() => _fois = v.round()),
                ),
              ] else
                TextFormField(
                  controller: _monthsCtl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Durée',
                    suffixText: 'mois',
                    helperText: 'Ex. 60 mois pour un crédit auto sur 5 ans',
                  ),
                  validator: (v) {
                    final n = int.tryParse((v ?? '').trim()) ?? 0;
                    if (n < 1 || n > 480) return 'Entre 1 et 480 mois';
                    return null;
                  },
                  onChanged: (_) => setState(() {}),
                ),
              const SizedBox(height: 12),
              Card(
                color: cs.primaryContainer,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    children: [
                      Icon(Icons.calculate_outlined,
                          color: cs.onPrimaryContainer),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text('Mensualité',
                            style: tt.bodyLarge
                                ?.copyWith(color: cs.onPrimaryContainer)),
                      ),
                      Text(_eur(_finalMonthly),
                          style: _tnum(tt.titleMedium).copyWith(
                              fontWeight: FontWeight.w800,
                              color: cs.onPrimaryContainer)),
                    ],
                  ),
                ),
              ),
              _moneyField(
                _monthlyCtl,
                'Mensualité réelle (facultatif)',
                helper: 'À remplir si elle diffère (intérêts, assurance…)',
                onChanged: () => setState(() {}),
              ),
              const SizedBox(height: 12),
              InputDecorator(
                decoration:
                    const InputDecoration(labelText: 'Première mensualité'),
                child: Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<int>(
                          isExpanded: true,
                          value: _sMonth,
                          items: [
                            for (var i = 0; i < 12; i++)
                              DropdownMenuItem<int>(
                                  value: i + 1, child: Text(_monthNames[i])),
                          ],
                          onChanged: (v) =>
                              setState(() => _sMonth = v ?? _sMonth),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<int>(
                          isExpanded: true,
                          value: _sYear,
                          items: [
                            for (final y in years)
                              DropdownMenuItem<int>(
                                  value: y, child: Text('$y')),
                          ],
                          onChanged: (v) =>
                              setState(() => _sYear = v ?? _sYear),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (end != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('Dernière mensualité : ${_monthLabelLower(end)}',
                      style:
                          tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
                ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _save,
                style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
                child: Text(isNew ? 'Ajouter le crédit' : 'Enregistrer'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ═════════════════════════ Onglet Livrets ═════════════════════════

class _LivretsTab extends StatelessWidget {
  const _LivretsTab({required this.store});
  final BudgetStore store;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
      children: [
        _SoldeBar(store: store),
        const SizedBox(height: 12),
        if (store.livrets.isNotEmpty) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Total épargné',
                            style: tt.bodyMedium
                                ?.copyWith(color: cs.onSurfaceVariant)),
                        const SizedBox(height: 2),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(_eur(store.totalSaved),
                              style: _tnum(tt.titleLarge).copyWith(
                                  color: _cSave,
                                  fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Objectifs cumulés',
                            style: tt.bodyMedium
                                ?.copyWith(color: cs.onSurfaceVariant)),
                        const SizedBox(height: 2),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(_eur(store.totalGoals),
                              style: _tnum(tt.titleLarge)
                                  .copyWith(fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (store.livrets.isEmpty)
          const _EmptyCard(
            icon: Icons.savings_outlined,
            text:
                'Aucun livret.\nAppuyez sur « Nouveau livret » pour commencer.',
          )
        else
          for (final l in store.livrets)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: _LivretCard(store: store, livret: l),
            ),
      ],
    );
  }
}

class _LivretCard extends StatelessWidget {
  const _LivretCard({required this.store, required this.livret});
  final BudgetStore store;
  final Livret livret;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final l = livret;
    final pct = (l.progress * 100).toStringAsFixed(l.progress >= 1 ? 0 : 1);
    final req = l.requiredMonthly;
    final est = l.estimatedEnd;
    final info = tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant);

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 4, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const _IconBadge(icon: Icons.savings_outlined, color: _cSave),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(l.name,
                      style:
                          tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                ),
                PopupMenuButton<String>(
                  onSelected: (v) async {
                    if (v == 'edit') {
                      _sheet(context, _LivretForm(store: store, livret: l));
                    } else {
                      final ok = await _confirm(
                        context,
                        title: 'Supprimer ce livret ?',
                        message:
                            '« ${l.name} » et son historique seront définitivement supprimés.',
                      );
                      if (ok) store.deleteLivret(l);
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                        value: 'edit',
                        child: ListTile(
                            leading: Icon(Icons.edit_outlined),
                            title: Text('Modifier'))),
                    PopupMenuItem(
                        value: 'delete',
                        child: ListTile(
                            leading: Icon(Icons.delete_outline),
                            title: Text('Supprimer'))),
                  ],
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: l.progress,
                      minHeight: 12,
                      color: _cSave,
                      backgroundColor: cs.surfaceContainerHighest,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text('$pct %',
                      style: tt.titleSmall?.copyWith(
                          color: _cSave, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(child: _Stat('Épargné', _eur(l.saved))),
                      Expanded(child: _Stat('Objectif', _eur(l.goal))),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                          child: _Stat('Reste à mettre', _eur(l.remaining),
                              highlight: true)),
                      Expanded(
                          child: _Stat('Versement / mois', _eur(l.monthly))),
                    ],
                  ),
                  if (l.target != null || est != null) ...[
                    const SizedBox(height: 12),
                    if (l.target != null)
                      Text('Objectif visé : ${_monthLabelLower(l.target!)}',
                          style: info),
                    if (l.targetPassed)
                      Text('La date d’objectif est dépassée.',
                          style: tt.bodyMedium?.copyWith(color: cs.error)),
                    if (req != null)
                      Row(
                        children: [
                          Expanded(
                            child: Text('Pour y arriver : ${_eur(req)} / mois',
                                style: info),
                          ),
                          if ((req - l.monthly).abs() > 0.005)
                            TextButton(
                              onPressed: () => store.updateLivret(
                                  l,
                                  l.name,
                                  l.goal,
                                  (req * 100).ceil() / 100,
                                  l.saved,
                                  l.target),
                              child: const Text('Appliquer'),
                            ),
                        ],
                      ),
                    if (est != null)
                      Text(
                          'Fin estimée au rythme actuel : ${_monthLabelLower(est)}',
                          style: info),
                  ],
                  const SizedBox(height: 16),
                  _action(context),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 4,
                    children: [
                      TextButton.icon(
                        onPressed: () async {
                          final v = await _askAmount(context,
                              title: 'Versement libre');
                          if (v != null) {
                            store.addDeposit(l, v, 'libre');
                          }
                        },
                        icon: const Icon(Icons.add),
                        label: const Text('Versement libre'),
                      ),
                      TextButton.icon(
                        onPressed: () => _sheet(
                            context, _HistorySheet(store: store, livret: l)),
                        icon: const Icon(Icons.history),
                        label: const Text('Historique'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _action(BuildContext context) {
    final l = livret;
    final d = l.monthlyDepositThisMonth;
    if (d != null) {
      return Column(
        children: [
          SizedBox(
            width: double.infinity,
            child: FilledButton.tonalIcon(
              onPressed: null,
              icon: const Icon(Icons.check_circle),
              label: Text('${_eur(d.amount)} validés ce mois-ci'),
              style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => store.undoPayment(l),
              icon: const Icon(Icons.undo),
              label: const Text('Annuler le versement'),
            ),
          ),
        ],
      );
    }
    if (l.goalReached) {
      return SizedBox(
        width: double.infinity,
        child: FilledButton.tonalIcon(
          onPressed: null,
          icon: const Icon(Icons.emoji_events_outlined),
          label: const Text('Objectif atteint 🎉'),
          style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
        ),
      );
    }
    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        onPressed: l.nextPayment <= 0
            ? null
            : () {
                final amount = store.validatePayment(l);
                if (amount <= 0) return;
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(SnackBar(
                    content: Text('${_eur(amount)} ajoutés à « ${l.name} »'),
                    action: SnackBarAction(
                        label: 'Annuler',
                        onPressed: () => store.undoPayment(l)),
                  ));
              },
        icon: const Icon(Icons.add_task),
        label: Text(l.nextPayment > 0
            ? 'Valider le versement du mois (${_eur(l.nextPayment)})'
            : 'Valider le versement du mois'),
        style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, {this.highlight = false});
  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(value,
              style: _tnum(tt.titleMedium).copyWith(
                  fontWeight: FontWeight.w700,
                  color: highlight ? cs.primary : cs.onSurface)),
        ),
      ],
    );
  }
}

class _HistorySheet extends StatelessWidget {
  const _HistorySheet({required this.store, required this.livret});
  final BudgetStore store;
  final Livret livret;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final items = [...livret.history]
          ..sort((a, b) => b.date.compareTo(a.date));
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 12, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Historique · ${livret.name}', style: tt.titleLarge),
              const SizedBox(height: 4),
              Text('Épargné : ${_eur(livret.saved)}',
                  style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
              const SizedBox(height: 8),
              if (items.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text('Aucun versement enregistré.',
                      style:
                          tt.bodyLarge?.copyWith(color: cs.onSurfaceVariant)),
                )
              else
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final d in items)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(_eur(d.amount), style: tt.titleMedium),
                          subtitle: Text(
                              '${_dateFr(d.date)} · ${d.isMonthly ? 'Versement du mois' : 'Versement libre'}'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Corriger',
                                icon: const Icon(Icons.edit_outlined),
                                onPressed: () async {
                                  final v = await _askAmount(context,
                                      title: 'Corriger le montant',
                                      initial: d.amount);
                                  if (v != null) {
                                    store.editDeposit(livret, d, v);
                                  }
                                },
                              ),
                              IconButton(
                                tooltip: 'Supprimer',
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () async {
                                  final ok = await _confirm(
                                    context,
                                    title: 'Supprimer ce versement ?',
                                    message:
                                        '${_eur(d.amount)} seront retirés du montant épargné.',
                                  );
                                  if (ok) store.removeDeposit(livret, d);
                                },
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

// ═════════════════════════ Onglet Historique ═════════════════════════

void _openMonth(BuildContext context, BudgetStore store, String key) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
        builder: (_) => MonthDetailPage(store: store, monthKey: key)),
  );
}

/// Flèche + pourcentage de variation par rapport au mois précédent.
Widget _delta(BuildContext context, double cur, double? prev,
    {required bool higherIsGood, bool asAmount = false}) {
  if (prev == null) return const SizedBox.shrink();
  final tt = Theme.of(context).textTheme;
  final cs = Theme.of(context).colorScheme;
  String text;
  Color color;
  if (asAmount) {
    final d = cur - prev;
    if (d.abs() < 0.005) {
      text = '= stable';
      color = cs.onSurfaceVariant;
    } else {
      text = d > 0 ? '▲ +${_eur(d)}' : '▼ ${_eur(d)}';
      final good = d > 0 ? higherIsGood : !higherIsGood;
      color = good ? _cSave : _cOut;
    }
  } else if (prev.abs() < 0.005) {
    if (cur.abs() < 0.005) return const SizedBox.shrink();
    text = 'nouveau';
    color = cs.onSurfaceVariant;
  } else {
    final pct = ((cur - prev) / prev.abs() * 100).round();
    if (pct == 0) {
      text = '= stable';
      color = cs.onSurfaceVariant;
    } else {
      text = pct > 0 ? '▲ +$pct %' : '▼ $pct %';
      final good = pct > 0 ? higherIsGood : !higherIsGood;
      color = good ? _cSave : _cOut;
    }
  }
  return Text(text,
      style: _tnum(tt.labelMedium)
          .copyWith(color: color, fontWeight: FontWeight.w700));
}

Widget _kvDelta(
  BuildContext context,
  String label,
  double cur,
  double? prev, {
  required bool higherIsGood,
  bool bold = false,
  Color? color,
  bool asAmount = false,
}) {
  final tt = Theme.of(context).textTheme;
  final style = _tnum(tt.bodyMedium).copyWith(
    color: color,
    fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
  );
  return Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Row(
      children: [
        Expanded(child: Text(label, style: style)),
        _delta(context, cur, prev,
            higherIsGood: higherIsGood, asAmount: asAmount),
        const SizedBox(width: 10),
        Text(_eur(cur), style: style),
      ],
    ),
  );
}

class _HistoryTab extends StatefulWidget {
  const _HistoryTab({required this.store});
  final BudgetStore store;

  @override
  State<_HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends State<_HistoryTab> {
  int _period = 6;
  int _metric = 0; // 0 solde, 1 épargne versée, 2 épargne cumulée
  int? _year;

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final entries = store.snapshots.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));

    if (entries.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            'L’historique se construit tout seul au fil des mois.\nAjoutez vos revenus et vos dépenses pour commencer.',
            textAlign: TextAlign.center,
            style: tt.bodyLarge?.copyWith(color: cs.onSurfaceVariant),
          ),
        ),
      );
    }

    final shown = entries.length > _period
        ? entries.sublist(entries.length - _period)
        : entries;
    final avgSaved =
        entries.fold(0.0, (s, e) => s + e.value.saved) / entries.length;
    final currentKey = _nowKey();

    // Courbe
    final labels = [
      for (final e in shown)
        '${_monthShort[_keyMonth(e.key) - 1]} ${_keyYear(e.key) % 100}',
    ];
    List<double> values;
    Color lineColor;
    if (_metric == 0) {
      values = [for (final e in shown) store.closingOf(e.key)];
      lineColor = _cIncome;
    } else if (_metric == 1) {
      values = [for (final e in shown) e.value.saved];
      lineColor = _cSave;
    } else {
      var run = 0.0;
      final cum = <double>[];
      for (final e in entries) {
        run += e.value.saved;
        cum.add(run);
      }
      values = cum.sublist(cum.length - shown.length);
      lineColor = _cSave;
    }

    // Liste filtrée par année
    final years = entries.map((e) => _keyYear(e.key)).toSet().toList()
      ..sort((a, b) => b.compareTo(a));
    final yr = (_year != null && years.contains(_year)) ? _year : null;
    final descending = entries.reversed
        .where((e) => yr == null || _keyYear(e.key) == yr)
        .toList();

    Widget legend(Color c, String label) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
            const SizedBox(width: 6),
            Text(label, style: tt.bodyMedium),
          ],
        );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        SegmentedButton<int>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 6, label: Text('6 mois')),
            ButtonSegment(value: 12, label: Text('12 mois')),
            ButtonSegment(value: 24, label: Text('24 mois')),
          ],
          selected: {_period},
          onSelectionChanged: (s) => setState(() => _period = s.first),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Revenus, dépenses et épargne',
                    style:
                        tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text('Touchez un mois pour ouvrir son détail.',
                    style:
                        tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                const SizedBox(height: 16),
                _MonthChart(
                  entries: shown,
                  onTap: (k) => _openMonth(context, store, k),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 16,
                  runSpacing: 6,
                  children: [
                    legend(_cIncome, 'Revenus'),
                    legend(_cOut, 'Dépenses'),
                    legend(_cSave, 'Épargne'),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Tendance',
                    style:
                        tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                SegmentedButton<int>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 0, label: Text('Solde')),
                    ButtonSegment(value: 1, label: Text('Épargne')),
                    ButtonSegment(value: 2, label: Text('Cumulée')),
                  ],
                  selected: {_metric},
                  onSelectionChanged: (s) => setState(() => _metric = s.first),
                ),
                const SizedBox(height: 6),
                Text(
                  _metric == 0
                      ? 'Solde disponible en fin de mois (report du mois précédent inclus).'
                      : _metric == 1
                          ? 'Épargne versée chaque mois.'
                          : 'Épargne versée cumulée depuis le début de l’historique.',
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 14),
                _LineChart(labels: labels, values: values, color: lineColor),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Épargne moyenne / mois',
                          style: tt.bodyMedium
                              ?.copyWith(color: cs.onSurfaceVariant)),
                      const SizedBox(height: 2),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(_eur(avgSaved),
                            style: _tnum(tt.titleLarge).copyWith(
                                color: _cSave, fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Total épargné',
                          style: tt.bodyMedium
                              ?.copyWith(color: cs.onSurfaceVariant)),
                      const SizedBox(height: 2),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(_eur(store.totalSaved),
                            style: _tnum(tt.titleLarge)
                                .copyWith(fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text('Détail par mois',
            style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text('Les flèches comparent chaque poste au mois précédent.',
            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
        if (years.length > 1) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              ChoiceChip(
                label: const Text('Tout'),
                selected: yr == null,
                onSelected: (_) => setState(() => _year = null),
              ),
              for (final y in years)
                ChoiceChip(
                  label: Text('$y'),
                  selected: yr == y,
                  onSelected: (_) => setState(() => _year = y),
                ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        for (final e in descending)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _MonthCard(
              store: store,
              monthKey: e.key,
              snap: e.value,
              isCurrent: e.key == currentKey,
            ),
          ),
      ],
    );
  }
}

/// Barres par mois, défilables, chaque mois est cliquable.
class _MonthChart extends StatelessWidget {
  const _MonthChart({required this.entries, required this.onTap});
  final List<MapEntry<String, Snapshot>> entries;
  final void Function(String monthKey) onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    var maxV = 1.0;
    for (final e in entries) {
      for (final v in [e.value.income, e.value.outflow, e.value.saved]) {
        if (v > maxV) maxV = v;
      }
    }
    const barArea = 150.0;

    Widget bar(double v, Color c) {
      final h = v <= 0 ? 2.0 : (barArea * v / maxV).clamp(2.0, barArea);
      return Container(
        width: 10,
        height: h.toDouble(),
        margin: const EdgeInsets.symmetric(horizontal: 1.5),
        decoration: BoxDecoration(
          color: c,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        var slot = constraints.maxWidth / entries.length;
        if (slot < 58) slot = 58;
        final total = slot * entries.length;
        return SizedBox(
          height: barArea + 38,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            reverse: true,
            child: SizedBox(
              width: total,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final e in entries)
                    SizedBox(
                      width: slot,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => onTap(e.key),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                bar(e.value.income, _cIncome),
                                bar(e.value.outflow, _cOut),
                                bar(e.value.saved, _cSave),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '${_monthShort[_keyMonth(e.key) - 1]} ${_keyYear(e.key) % 100}',
                              style: tt.bodySmall?.copyWith(
                                  fontSize: 11, color: cs.onSurfaceVariant),
                            ),
                            const SizedBox(height: 4),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _LineChart extends StatelessWidget {
  const _LineChart({
    required this.labels,
    required this.values,
    required this.color,
  });
  final List<String> labels;
  final List<double> values;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (values.isEmpty) return const SizedBox.shrink();
    var hi = values.first;
    var lo = values.first;
    for (final v in values) {
      if (v > hi) hi = v;
      if (v < lo) lo = v;
    }
    return Column(
      children: [
        SizedBox(
          height: 170,
          width: double.infinity,
          child: CustomPaint(
            painter: _LinePainter(
              values: values,
              labels: labels,
              color: color,
              gridColor: cs.outlineVariant.withAlpha(120),
              textColor: cs.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: _Stat('Dernier', _eur(values.last))),
            Expanded(child: _Stat('Plus haut', _eur(hi))),
            Expanded(child: _Stat('Plus bas', _eur(lo))),
          ],
        ),
      ],
    );
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter({
    required this.values,
    required this.labels,
    required this.color,
    required this.gridColor,
    required this.textColor,
  });
  final List<double> values;
  final List<String> labels;
  final Color color;
  final Color gridColor;
  final Color textColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    const left = 10.0;
    const right = 10.0;
    const top = 12.0;
    const bottom = 24.0;
    final w = size.width - left - right;
    final h = size.height - top - bottom;

    var minV = values.first;
    var maxV = values.first;
    for (final v in values) {
      if (v < minV) minV = v;
      if (v > maxV) maxV = v;
    }
    if (minV > 0) minV = 0;
    if (maxV < 0) maxV = 0;
    if (maxV - minV < 1) maxV = minV + 1;

    double xFor(int i) =>
        values.length == 1 ? left + w / 2 : left + w * i / (values.length - 1);
    double yFor(double v) => top + h * (1 - (v - minV) / (maxV - minV));

    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final v in <double>[minV, maxV]) {
      final y = yFor(v);
      canvas.drawLine(Offset(left, y), Offset(size.width - right, y), grid);
    }
    final zeroY = yFor(0);
    canvas.drawLine(
      Offset(left, zeroY),
      Offset(size.width - right, zeroY),
      Paint()
        ..color = textColor.withAlpha(140)
        ..strokeWidth = 1.2,
    );

    final line = Path();
    final fill = Path();
    for (var i = 0; i < values.length; i++) {
      final x = xFor(i);
      final y = yFor(values[i]);
      if (i == 0) {
        line.moveTo(x, y);
        fill.moveTo(x, zeroY);
        fill.lineTo(x, y);
      } else {
        line.lineTo(x, y);
        fill.lineTo(x, y);
      }
    }
    fill.lineTo(xFor(values.length - 1), zeroY);
    fill.close();
    canvas.drawPath(
      fill,
      Paint()
        ..color = color.withAlpha(36)
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..strokeWidth = 3
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );

    final dot = Paint()..color = color;
    for (var i = 0; i < values.length; i++) {
      canvas.drawCircle(Offset(xFor(i), yFor(values[i])), 4, dot);
    }

    final step = values.length > 8 ? (values.length / 6).ceil() : 1;
    for (var i = 0; i < values.length; i++) {
      if ((values.length - 1 - i) % step != 0) continue;
      final tp = TextPainter(
        text: TextSpan(
          text: i < labels.length ? labels[i] : '',
          style: TextStyle(color: textColor, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      var dx = xFor(i) - tp.width / 2;
      if (dx < 0) dx = 0;
      if (dx + tp.width > size.width) dx = size.width - tp.width;
      tp.paint(canvas, Offset(dx, size.height - bottom + 7));
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

class _MonthCard extends StatelessWidget {
  const _MonthCard({
    required this.store,
    required this.monthKey,
    required this.snap,
    required this.isCurrent,
  });
  final BudgetStore store;
  final String monthKey;
  final Snapshot snap;
  final bool isCurrent;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final prevKey = _addMonths(monthKey, -1);
    final prev = store.snapshots[prevKey];
    final prevCats = prev == null ? null : store.variableByCategory(prevKey);
    final deposits = store.depositsByLivret(monthKey);
    final varCats = store.variableByCategory(monthKey).entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final rate = snap.income > 0 ? snap.saved / snap.income * 100 : null;
    final balColor = snap.balance < -0.004 ? cs.error : cs.primary;
    final carry = store.carryInOf(monthKey);
    final closing = store.closingOf(monthKey);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openMonth(context, store, monthKey),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isCurrent
                    ? '${_monthLabel(monthKey)} (en cours)'
                    : _monthLabel(monthKey),
                style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 2),
              if (carry.abs() > 0.004) _kv(context, 'Report du mois précédent', _eur(carry)),
              _kvDelta(context, 'Revenus', snap.income, prev?.income,
                  higherIsGood: true),
              _kvDelta(context, 'Charges fixes', snap.charges, prev?.charges,
                  higherIsGood: false),
              _kvDelta(
                  context, 'Dépenses variables', snap.variable, prev?.variable,
                  higherIsGood: false),
              _kvDelta(context, 'Crédits', snap.credits, prev?.credits,
                  higherIsGood: false),
              _kvDelta(context, 'Épargne versée', snap.saved, prev?.saved,
                  higherIsGood: true),
              const SizedBox(height: 8),
              Divider(color: cs.outlineVariant, height: 1),
              _kvDelta(context, 'Solde du mois', snap.balance, prev?.balance,
                  higherIsGood: true,
                  bold: true,
                  color: balColor,
                  asAmount: true),
              _kv(context, 'Solde de fin de mois', _eur(closing),
                  bold: true, color: closing < -0.004 ? cs.error : cs.primary),
              if (rate != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('Taux d’épargne : ${rate.toStringAsFixed(1)} %',
                      style:
                          tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
                ),
              if (varCats.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text('Dépenses variables par catégorie',
                    style:
                        tt.labelLarge?.copyWith(color: cs.onSurfaceVariant)),
                for (final d in varCats)
                  _kvDelta(context, d.key, d.value,
                      prevCats == null ? null : (prevCats[d.key] ?? 0),
                      higherIsGood: false),
              ],
              if (deposits.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text('Épargne par livret',
                    style:
                        tt.labelLarge?.copyWith(color: cs.onSurfaceVariant)),
                for (final d in deposits.entries)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      children: [
                        Expanded(
                            child: Text(d.key, style: tt.bodyMedium)),
                        Text(_eur(d.value),
                            style: _tnum(tt.bodyMedium)
                                .copyWith(fontWeight: FontWeight.w500)),
                      ],
                    ),
                  ),
              ],
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Voir le détail',
                        style: tt.labelLarge?.copyWith(
                            color: cs.primary, fontWeight: FontWeight.w700)),
                    Icon(Icons.chevron_right, color: cs.primary),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ═════════════════════════ Détail d'un mois ═════════════════════════

class MonthDetailPage extends StatelessWidget {
  const MonthDetailPage(
      {super.key, required this.store, required this.monthKey});
  final BudgetStore store;
  final String monthKey;

  Widget _block(BuildContext context, String title, List<Widget> children,
      {String? subtitle}) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            if (subtitle != null)
              Text(subtitle,
                  style: _tnum(tt.bodySmall)
                      .copyWith(color: cs.onSurfaceVariant)),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _itemRow(BuildContext context, String name, double amount) {
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(child: Text(name, style: tt.bodyMedium)),
          const SizedBox(width: 8),
          Text(_eur(amount),
              style:
                  _tnum(tt.bodyMedium).copyWith(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _note(BuildContext context, String text) {
    final cs = Theme.of(context).colorScheme;
    return Text(text,
        style: Theme.of(context)
            .textTheme
            .bodyMedium
            ?.copyWith(color: cs.onSurfaceVariant));
  }

  void _go(BuildContext context, String key) {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
          builder: (_) => MonthDetailPage(store: store, monthKey: key)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final cs = Theme.of(context).colorScheme;
        final tt = Theme.of(context).textTheme;
        final snap = store.snapshots[monthKey];
        if (snap == null) {
          return Scaffold(
            appBar: AppBar(title: Text(_monthLabel(monthKey))),
            body: const Center(child: Text('Aucune donnée pour ce mois.')),
          );
        }

        final keys = store.snapshots.keys.toList()..sort();
        final idx = keys.indexOf(monthKey);
        final earlier = idx > 0 ? keys[idx - 1] : null;
        final later = (idx >= 0 && idx < keys.length - 1) ? keys[idx + 1] : null;
        final prevKey = _addMonths(monthKey, -1);
        final prev = store.snapshots[prevKey];
        final prevCats = prev == null ? null : store.variableByCategory(prevKey);
        final cats = store.variableByCategory(monthKey).entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
        final expenses = store.variablesOf(monthKey);
        final deposits = store.depositsOf(monthKey);
        final rate = snap.income > 0 ? snap.saved / snap.income * 100 : null;
        final negative = snap.balance < -0.004;
        final white70 = Colors.white.withAlpha(185);
        final carry = store.carryInOf(monthKey);
        final closing = store.closingOf(monthKey);

        // Crédits du mois : détail conservé, sinon recalculé.
        final creditItems = snap.creditItems ??
            [
              for (final c in store.credits)
                if (c.dueIn(monthKey))
                  SnapItem('${c.name} · mensualité ${c.indexIn(monthKey)}/${c.months}',
                      c.monthly),
            ];

        // Dépenses regroupées par jour
        final days = <String, List<VarExpense>>{};
        for (final v in expenses) {
          days.putIfAbsent(v.date, () => []).add(v);
        }
        final dayKeys = days.keys.toList()..sort((a, b) => b.compareTo(a));

        Widget hero = Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: negative
                  ? const [Color(0xFF7F1D1D), Color(0xFFB91C1C)]
                  : const [Color(0xFF0B2A4A), Color(0xFF1D5C9E)],
            ),
            borderRadius: BorderRadius.circular(20),
          ),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_monthLabel(monthKey).toUpperCase(),
                  style: tt.labelMedium
                      ?.copyWith(color: white70, letterSpacing: 1.2)),
              const SizedBox(height: 10),
              Text('Solde de fin de mois',
                  style: tt.titleMedium?.copyWith(color: white70)),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(_eur(closing),
                    style: _tnum(tt.displaySmall).copyWith(
                        color: Colors.white, fontWeight: FontWeight.bold)),
              ),
              const SizedBox(height: 8),
              Text(
                'Report ${_eur(carry)} · solde du mois ${_eur(snap.balance)}',
                style: _tnum(tt.bodyMedium).copyWith(color: white70),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Revenus',
                            style: tt.bodySmall?.copyWith(color: white70)),
                        Text(_eur(snap.income),
                            style: _tnum(tt.titleMedium).copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Sorties',
                            style: tt.bodySmall?.copyWith(color: white70)),
                        Text(_eur(snap.outflow + snap.saved),
                            style: _tnum(tt.titleMedium).copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        );

        final List<Widget> content = [
          hero,
          const SizedBox(height: 12),
          _block(context, 'Résumé', [
            if (carry.abs() > 0.004)
              _kv(context, 'Report du mois précédent', _eur(carry)),
            _kvDelta(context, 'Revenus', snap.income, prev?.income,
                higherIsGood: true),
            _kvDelta(context, 'Charges fixes', snap.charges, prev?.charges,
                higherIsGood: false),
            _kvDelta(
                context, 'Dépenses variables', snap.variable, prev?.variable,
                higherIsGood: false),
            _kvDelta(context, 'Crédits', snap.credits, prev?.credits,
                higherIsGood: false),
            _kvDelta(context, 'Épargne versée', snap.saved, prev?.saved,
                higherIsGood: true),
            const SizedBox(height: 8),
            Divider(color: cs.outlineVariant, height: 1),
            _kvDelta(context, 'Solde du mois', snap.balance, prev?.balance,
                higherIsGood: true,
                bold: true,
                color: negative ? cs.error : cs.primary,
                asAmount: true),
            _kv(context, 'Solde de fin de mois', _eur(closing),
                bold: true, color: closing < -0.004 ? cs.error : cs.primary),
            if (rate != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: _note(context,
                    'Taux d’épargne : ${rate.toStringAsFixed(1)} %'),
              ),
            if (prev == null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: _note(context,
                    'Pas de comparaison : le mois précédent n’est pas dans l’historique.'),
              ),
          ]),
          const SizedBox(height: 12),
          _RepartitionCard(
            income: snap.income,
            fixed: snap.charges,
            variable: snap.variable,
            credits: snap.credits,
            saved: snap.saved,
            carry: carry,
            title: 'Répartition du mois',
          ),
        ];

        if (cats.isNotEmpty) {
          content.add(const SizedBox(height: 12));
          content.add(_block(
            context,
            'Dépenses variables par catégorie',
            [
              _stackedBar([
                for (final e in cats) _Seg(_varColor(e.key), e.key, e.value),
              ], snap.variable > 0 ? snap.variable : 1),
              const SizedBox(height: 10),
              for (final e in cats)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                            color: _varColor(e.key), shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                          child: Text(e.key, style: tt.bodyMedium)),
                      _delta(context, e.value,
                          prevCats == null ? null : (prevCats[e.key] ?? 0),
                          higherIsGood: false),
                      const SizedBox(width: 10),
                      Text(_eur(e.value),
                          style: _tnum(tt.bodyMedium)
                              .copyWith(fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
            ],
          ));
        }

        content.add(const SizedBox(height: 12));
        content.add(_block(
          context,
          'Revenus',
          (() {
            final rows = <Widget>[];
            for (final i in snap.incomeItems ?? const <SnapItem>[]) {
              rows.add(_itemRow(context, i.name, i.amount));
            }
            for (final i in store.oneTimeIncomesOf(monthKey)) {
              rows.add(_itemRow(context, '${i.name} · ${_incomeSubtitle(i).toLowerCase()}', i.amount));
            }
            if (rows.isEmpty) {
              rows.add(_note(
                  context,
                  snap.incomeItems == null
                      ? 'Détail non conservé pour ce mois (antérieur à la version 2.1).'
                      : 'Aucun revenu enregistré.'));
            }
            return rows;
          })(),
        ));

        content.add(const SizedBox(height: 12));
        content.add(_block(
          context,
          'Charges fixes',
          snap.chargeItems == null
              ? [_note(context, 'Détail non conservé pour ce mois (antérieur à la version 2.1).')]
              : snap.chargeItems!.isEmpty
                  ? [_note(context, 'Aucune charge fixe enregistrée.')]
                  : [
                      for (final c in snap.chargeItems!)
                        _itemRow(context, c.name, c.amount),
                    ],
        ));

        content.add(const SizedBox(height: 12));
        content.add(_block(
          context,
          'Crédits et paiements en plusieurs fois',
          creditItems.isEmpty
              ? [_note(context, 'Aucune mensualité ce mois-là.')]
              : [for (final c in creditItems) _itemRow(context, c.name, c.amount)],
        ));

        content.add(const SizedBox(height: 12));
        content.add(_block(
          context,
          'Dépenses variables',
          expenses.isEmpty
              ? [_note(context, 'Aucune dépense variable enregistrée.')]
              : [
                  for (final k in dayKeys) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 6, bottom: 4),
                      child: Text(_dayLabel(k),
                          style: tt.labelLarge
                              ?.copyWith(color: cs.onSurfaceVariant)),
                    ),
                    for (final v in days[k]!)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: _IconBadge(
                            icon: _varIcon(v.category),
                            color: _varColor(v.category)),
                        title: Text(v.note.isEmpty ? v.category : v.note,
                            style: tt.titleSmall
                                ?.copyWith(fontWeight: FontWeight.w600)),
                        subtitle: v.note.isEmpty ? null : Text(v.category),
                        trailing: Text('- ${_eur(v.amount)}',
                            style: _tnum(tt.titleSmall)
                                .copyWith(fontWeight: FontWeight.w700)),
                        onTap: () =>
                            _sheet(context, VarForm(store: store, expense: v)),
                      ),
                  ],
                ],
          subtitle: expenses.isEmpty
              ? null
              : '${expenses.length} dépense${expenses.length > 1 ? 's' : ''} · touchez-en une pour la corriger',
        ));

        content.add(const SizedBox(height: 12));
        content.add(_block(
          context,
          'Épargne versée',
          deposits.isEmpty
              ? [_note(context, 'Aucun versement ce mois-là.')]
              : [
                  for (final e in deposits)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const _IconBadge(
                          icon: Icons.savings_outlined, color: _cSave),
                      title: Text(e.key,
                          style: tt.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w600)),
                      subtitle: Text(
                          '${_dateFr(e.value.date)} · ${e.value.isMonthly ? 'Versement du mois' : 'Versement libre'}'),
                      trailing: Text(_eur(e.value.amount),
                          style: _tnum(tt.titleSmall)
                              .copyWith(fontWeight: FontWeight.w700)),
                    ),
                ],
        ));

        return Scaffold(
          appBar: AppBar(
            title: Text(_monthLabel(monthKey)),
            actions: [
              IconButton(
                tooltip: 'Mois précédent',
                icon: const Icon(Icons.chevron_left),
                onPressed: earlier == null ? null : () => _go(context, earlier),
              ),
              IconButton(
                tooltip: 'Mois suivant',
                icon: const Icon(Icons.chevron_right),
                onPressed: later == null ? null : () => _go(context, later),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: content,
          ),
        );
      },
    );
  }
}

// ═════════════════════════ Formulaires ═════════════════════════

String _incomeSubtitle(Income i) {
  final m = i.month;
  if (m == null) return _freqSubtitle(i.every, i.start, noun: 'versement');
  final mName = _monthNames[_keyMonth(m) - 1].toLowerCase();
  final when = i.day > 0 ? 'Reçu le ${i.day} $mName' : 'Reçu en $mName';
  return m == _nowKey() ? when : '$when · compté dans $mName';
}

/// Champ de texte avec liste de choix (on peut aussi écrire soi-même).
class _PickField extends StatefulWidget {
  const _PickField({
    super.key,
    required this.controller,
    required this.label,
    required this.title,
    required this.options,
    this.helper,
    this.validator,
  });
  final TextEditingController controller;
  final String label;
  final String title;
  final List<String> options;
  final String? helper;
  final String? Function(String?)? validator;

  @override
  State<_PickField> createState() => _PickFieldState();
}

class _PickFieldState extends State<_PickField> {
  final FocusNode _focus = FocusNode();
  late bool _typing;

  @override
  void initState() {
    super.initState();
    final t = widget.controller.text.trim();
    _typing = t.isNotEmpty && !widget.options.contains(t);
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    FocusScope.of(context).unfocus();
    final choice = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _OptionsSheet(
        title: widget.title,
        options: widget.options,
        current: widget.controller.text.trim(),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == _OptionsSheet.customKey) {
      setState(() => _typing = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
      return;
    }
    setState(() {
      widget.controller.text = choice;
      _typing = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: TextFormField(
        controller: widget.controller,
        focusNode: _focus,
        readOnly: !_typing,
        textCapitalization: TextCapitalization.sentences,
        onTap: _typing ? null : _pick,
        decoration: InputDecoration(
          labelText: widget.label,
          helperText: widget.helper,
          suffixIcon: IconButton(
            tooltip: 'Choisir dans la liste',
            icon: const Icon(Icons.arrow_drop_down_circle_outlined),
            onPressed: _pick,
          ),
        ),
        validator: widget.validator,
      ),
    );
  }
}

class _OptionsSheet extends StatelessWidget {
  const _OptionsSheet({
    required this.title,
    required this.options,
    required this.current,
  });
  static const String customKey = '__custom__';
  final String title;
  final List<String> options;
  final String current;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text(title, style: tt.titleLarge),
        ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final o in options)
                ListTile(
                  title: Text(o),
                  trailing:
                      o == current ? Icon(Icons.check, color: cs.primary) : null,
                  onTap: () => Navigator.pop(context, o),
                ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: const Text('Saisir moi-même…'),
                onTap: () => Navigator.pop(context, customKey),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Choix de la fréquence (chaque mois, bimestriel, trimestriel, semestriel).
class _FreqField extends StatelessWidget {
  const _FreqField({
    required this.every,
    required this.month,
    required this.year,
    required this.noun,
    required this.onEvery,
    required this.onMonth,
    required this.onYear,
  });
  final int every;
  final int month;
  final int year;
  final String noun;
  final void Function(int) onEvery;
  final void Function(int) onMonth;
  final void Function(int) onYear;

  static const List<int> options = [1, 2, 3, 6];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final nowYear = DateTime.now().year;
    final first = year < nowYear - 2 ? year : nowYear - 2;
    final last = year > nowYear + 3 ? year : nowYear + 3;
    final years = [for (var y = first; y <= last; y++) y];
    final next = every > 1 ? _nextDue(every, _keyOf(year, month)) : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Fréquence',
            style: tt.labelLarge?.copyWith(color: cs.onSurfaceVariant)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final e in options)
              ChoiceChip(
                label: Text(_freqChipLabel(e)),
                selected: every == e,
                onSelected: (_) => onEvery(e),
              ),
          ],
        ),
        if (every > 1) ...[
          const SizedBox(height: 12),
          InputDecorator(
            decoration: InputDecoration(
                labelText: 'Mois d’un $noun (le dernier ou le prochain)'),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<int>(
                      isExpanded: true,
                      value: month,
                      items: [
                        for (var i = 0; i < 12; i++)
                          DropdownMenuItem<int>(
                              value: i + 1, child: Text(_monthNames[i])),
                      ],
                      onChanged: (v) => onMonth(v ?? month),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<int>(
                      isExpanded: true,
                      value: year,
                      items: [
                        for (final y in years)
                          DropdownMenuItem<int>(value: y, child: Text('$y')),
                      ],
                      onChanged: (v) => onYear(v ?? year),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (next != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Prochain $noun : ${_monthLabelLower(next)}',
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
            ),
        ],
      ],
    );
  }
}

class _IncomeForm extends StatefulWidget {
  const _IncomeForm({required this.store, this.income});
  final BudgetStore store;
  final Income? income;

  @override
  State<_IncomeForm> createState() => _IncomeFormState();
}

class _IncomeFormState extends State<_IncomeForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _amount;
  late bool _recurring;
  late String _month;
  late int _day;
  late int _every;
  late int _sMonth;
  late int _sYear;

  @override
  void initState() {
    super.initState();
    final i = widget.income;
    _every = i?.every ?? 1;
    final st = i?.start ?? _nowKey();
    _sMonth = _keyMonth(st);
    _sYear = _keyYear(st);
    _name = TextEditingController(text: i?.name ?? '');
    _amount = TextEditingController(text: _num(i?.amount ?? 0));
    _recurring = i != null && i.month == null;
    _month = i?.month ?? _nowKey();
    _day = (i != null && i.day > 0) ? i.day : DateTime.now().day;
    final max = _daysInMonth(_month);
    if (_day > max) _day = max;
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final name = _name.text.trim();
    final amount = _parse(_amount.text);
    final month = _recurring ? null : _month;
    final day = _recurring ? 0 : _day;
    final every = _recurring ? _every : 1;
    final start = (_recurring && every > 1) ? _keyOf(_sYear, _sMonth) : null;
    final i = widget.income;
    if (i == null) {
      widget.store.addIncome(name, amount, month, day, every, start);
    } else {
      widget.store.updateIncome(i, name, amount, month, day, every, start);
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final now = _nowKey();
    final monthOptions = <String>{now, _addMonths(now, -1), _month}.toList()
      ..sort((a, b) => b.compareTo(a));
    final maxDay = _daysInMonth(_month);
    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.income == null ? 'Nouveau revenu' : 'Modifier le revenu',
                  style: tt.titleLarge),
              const SizedBox(height: 16),
              _PickField(
                controller: _name,
                label: 'Source de revenu',
                title: 'Source de revenu',
                options: _incomeOptions,
                helper: 'Touchez pour choisir dans la liste',
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Choisissez ou saisissez une source'
                    : null,
              ),
              _moneyField(_amount, 'Montant',
                  required: true, last: true, onSubmit: _submit),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Revenu qui se répète'),
                subtitle: const Text(
                    'Désactivé : reçu une seule fois (salaire, prime, CAF…)'),
                value: _recurring,
                onChanged: (v) => setState(() => _recurring = v),
              ),
              if (_recurring) ...[
                const SizedBox(height: 8),
                _FreqField(
                  every: _every,
                  month: _sMonth,
                  year: _sYear,
                  noun: 'versement',
                  onEvery: (v) => setState(() => _every = v),
                  onMonth: (v) => setState(() => _sMonth = v),
                  onYear: (v) => setState(() => _sYear = v),
                ),
                const SizedBox(height: 8),
                Text(
                  'Si le montant change (recalcul des ressources, nouvelle prime…), modifiez-le ici : les mois passés ne bougent pas.',
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
              if (!_recurring) ...[
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: InputDecorator(
                        decoration: const InputDecoration(labelText: 'Jour'),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<int>(
                            isExpanded: true,
                            value: _day,
                            items: [
                              for (var d = 1; d <= maxDay; d++)
                                DropdownMenuItem<int>(
                                    value: d, child: Text('$d')),
                            ],
                            onChanged: (v) => setState(() => _day = v ?? _day),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 3,
                      child: InputDecorator(
                        decoration:
                            const InputDecoration(labelText: 'Mois de réception'),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            isExpanded: true,
                            value: _month,
                            items: [
                              for (final m in monthOptions)
                                DropdownMenuItem<String>(
                                    value: m, child: Text(_monthLabel(m))),
                            ],
                            onChanged: (v) {
                              if (v == null) return;
                              setState(() {
                                _month = v;
                                final mx = _daysInMonth(v);
                                if (_day > mx) _day = mx;
                              });
                            },
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Le revenu est compté dans son mois de réception. Ce qui reste en fin de mois est reporté sur le mois suivant.',
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _submit,
                style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
                child: Text(widget.income == null ? 'Ajouter' : 'Enregistrer'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChargeForm extends StatefulWidget {
  const _ChargeForm({required this.store, this.charge});
  final BudgetStore store;
  final Charge? charge;

  @override
  State<_ChargeForm> createState() => _ChargeFormState();
}

class _ChargeFormState extends State<_ChargeForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _amount;
  late final TextEditingController _day;
  late int _every;
  late int _sMonth;
  late int _sYear;

  @override
  void initState() {
    super.initState();
    final c = widget.charge;
    _name = TextEditingController(text: c?.name ?? '');
    _amount = TextEditingController(text: _num(c?.amount ?? 0));
    _day = TextEditingController(
        text: (c != null && c.day > 0) ? '${c.day}' : '');
    _every = c?.every ?? 1;
    final st = c?.start ?? _nowKey();
    _sMonth = _keyMonth(st);
    _sYear = _keyYear(st);
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _day.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final name = _name.text.trim();
    final amount = _parse(_amount.text);
    final day = int.tryParse(_day.text.trim()) ?? 0;
    final start = _every > 1 ? _keyOf(_sYear, _sMonth) : null;
    final c = widget.charge;
    if (c == null) {
      widget.store.addCharge(name, amount, day, _every, start);
    } else {
      widget.store.updateCharge(c, name, amount, day, _every, start);
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.charge == null ? 'Nouvelle charge' : 'Modifier la charge',
                  style: tt.titleLarge),
              const SizedBox(height: 16),
              TextFormField(
                controller: _name,
                autofocus: widget.charge == null,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.next,
                decoration:
                    const InputDecoration(labelText: 'Nom (ex. Loyer, Eau)'),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Saisissez un nom' : null,
              ),
              _moneyField(_amount, 'Montant à chaque paiement', required: true),
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: TextFormField(
                  controller: _day,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Jour de prélèvement (facultatif)',
                    helperText: 'De 1 à 31',
                  ),
                  validator: (v) {
                    final t = (v ?? '').trim();
                    if (t.isEmpty) return null;
                    final n = int.tryParse(t);
                    if (n == null || n < 1 || n > 31) return 'Entre 1 et 31';
                    return null;
                  },
                  onFieldSubmitted: (_) => _submit(),
                ),
              ),
              const SizedBox(height: 16),
              _FreqField(
                every: _every,
                month: _sMonth,
                year: _sYear,
                noun: 'paiement',
                onEvery: (v) => setState(() => _every = v),
                onMonth: (v) => setState(() => _sMonth = v),
                onYear: (v) => setState(() => _sYear = v),
              ),
              const SizedBox(height: 8),
              Text(
                'Une charge bimestrielle, trimestrielle ou semestrielle n’est comptée que le mois où elle est payée.',
                style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _submit,
                style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
                child: Text(widget.charge == null ? 'Ajouter' : 'Enregistrer'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LivretForm extends StatefulWidget {
  const _LivretForm({required this.store, this.livret});
  final BudgetStore store;
  final Livret? livret;

  @override
  State<_LivretForm> createState() => _LivretFormState();
}

class _LivretFormState extends State<_LivretForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _goal;
  late final TextEditingController _monthly;
  late final TextEditingController _saved;
  late bool _hasTarget;
  late int _tMonth;
  late int _tYear;

  @override
  void initState() {
    super.initState();
    final l = widget.livret;
    _name = TextEditingController(text: l?.name ?? '');
    _goal = TextEditingController(text: _num(l?.goal ?? 0));
    _monthly = TextEditingController(text: _num(l?.monthly ?? 0));
    _saved = TextEditingController(text: _num(l?.saved ?? 0));
    _hasTarget = l?.target != null;
    final base = l?.target ?? _addMonths(_nowKey(), 12);
    _tMonth = _keyMonth(base);
    _tYear = _keyYear(base);
  }

  @override
  void dispose() {
    _name.dispose();
    _goal.dispose();
    _monthly.dispose();
    _saved.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final name = _name.text.trim();
    final goal = _parse(_goal.text);
    final monthly = _parse(_monthly.text);
    final saved = _parse(_saved.text);
    final target = _hasTarget ? _keyOf(_tYear, _tMonth) : null;
    final l = widget.livret;
    if (l == null) {
      widget.store.addLivret(name, goal, monthly, saved, target);
    } else {
      widget.store.updateLivret(l, name, goal, monthly, saved, target);
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final nowYear = DateTime.now().year;
    final firstYear = _tYear < nowYear ? _tYear : nowYear;
    final lastYear = _tYear > nowYear + 30 ? _tYear : nowYear + 30;
    final years = [for (var y = firstYear; y <= lastYear; y++) y];

    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.livret == null ? 'Nouveau livret' : 'Modifier le livret',
                  style: tt.titleLarge),
              const SizedBox(height: 16),
              TextFormField(
                controller: _name,
                autofocus: widget.livret == null,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Nom du livret'),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Saisissez un nom' : null,
              ),
              _moneyField(_goal, 'Objectif financier total', required: true),
              _moneyField(_monthly, 'Versement mensuel prévu', required: true),
              _moneyField(_saved, 'Montant déjà épargné',
                  last: true, onSubmit: _submit),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Date d’objectif'),
                subtitle: const Text(
                    'L’app calcule le versement mensuel nécessaire.'),
                value: _hasTarget,
                onChanged: (v) => setState(() => _hasTarget = v),
              ),
              if (_hasTarget)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: InputDecorator(
                          decoration: const InputDecoration(labelText: 'Mois'),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<int>(
                              isExpanded: true,
                              value: _tMonth,
                              items: [
                                for (var i = 0; i < 12; i++)
                                  DropdownMenuItem<int>(
                                      value: i + 1, child: Text(_monthNames[i])),
                              ],
                              onChanged: (v) =>
                                  setState(() => _tMonth = v ?? _tMonth),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: InputDecorator(
                          decoration: const InputDecoration(labelText: 'Année'),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<int>(
                              isExpanded: true,
                              value: _tYear,
                              items: [
                                for (final y in years)
                                  DropdownMenuItem<int>(
                                      value: y, child: Text('$y')),
                              ],
                              onChanged: (v) =>
                                  setState(() => _tYear = v ?? _tYear),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _submit,
                style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
                child: Text(
                    widget.livret == null ? 'Créer le livret' : 'Enregistrer'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ═════════════════════════ Réglages ═════════════════════════

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.store});
  final BudgetStore store;

  Widget _title(BuildContext context, String text) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 24, 4, 8),
      child: Text(text,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
              color: cs.primary,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8)),
    );
  }

  void _snack(BuildContext context, String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _openPin(BuildContext context, PinMode mode, String done) async {
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
          builder: (_) => PinFlowPage(store: store, mode: mode)),
    );
    if (ok == true && context.mounted) _snack(context, done);
  }

  Future<void> _pinTap(BuildContext context) async {
    if (!store.hasPin) {
      await _openPin(context, PinMode.setup, 'Code PIN activé');
      return;
    }
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Code PIN'),
        children: [
          SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, 'change'),
              child: const Text('Changer le code')),
          SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, 'remove'),
              child: const Text('Désactiver le code')),
        ],
      ),
    );
    if (!context.mounted) return;
    if (choice == 'change') {
      await _openPin(context, PinMode.change, 'Code PIN modifié');
    } else if (choice == 'remove') {
      await _openPin(context, PinMode.remove, 'Code PIN désactivé');
    }
  }

  Future<void> _reminderTap(BuildContext context) async {
    final v = await showDialog<int>(
      context: context,
      builder: (_) => _ReminderDialog(initial: store.reminderDay),
    );
    if (v != null) store.setReminderDay(v);
  }

  Future<void> _copyBackup(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: store.exportBackup()));
    if (context.mounted) {
      _snack(context,
          'Sauvegarde copiée. Collez-la dans vos notes ou un message à vous-même.');
    }
  }

  Future<void> _restore(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _RestoreDialog(store: store),
    );
    if (ok == true && context.mounted) {
      _snack(context, 'Données restaurées');
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: const Text('Réglages')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
          children: [
            _title(context, 'APPARENCE'),
            SegmentedButton<ThemeMode>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: ThemeMode.system, label: Text('Auto')),
                ButtonSegment(value: ThemeMode.light, label: Text('Clair')),
                ButtonSegment(value: ThemeMode.dark, label: Text('Sombre')),
              ],
              selected: {store.themeMode},
              onSelectionChanged: (s) => store.setTheme(s.first),
            ),
            _title(context, 'SÉCURITÉ'),
            Card(
              child: ListTile(
                leading: const Icon(Icons.lock_outline),
                title: const Text('Code PIN'),
                subtitle: Text(store.hasPin
                    ? 'Activé : l’app se verrouille quand vous la quittez'
                    : 'Désactivé'),
                onTap: () => _pinTap(context),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
              child: Text(
                'Le code PIN empêche un simple curieux d’ouvrir l’app, mais il ne chiffre pas les données. Si vous l’oubliez, il faudra réinstaller l’app : faites une sauvegarde avant.',
                style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
            _title(context, 'RAPPEL'),
            Card(
              child: ListTile(
                leading: const Icon(Icons.notifications_none),
                title: const Text('Rappel des versements'),
                subtitle: Text(store.reminderDay == 0
                    ? 'Désactivé'
                    : 'Bandeau dans l’app à partir du ${store.reminderDay} du mois'),
                onTap: () => _reminderTap(context),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
              child: Text(
                'Le rappel s’affiche en haut de l’onglet Budget tant que des versements ne sont pas validés. Ce n’est pas une notification système.',
                style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
            _title(context, 'DONNÉES'),
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.copy_all_outlined),
                    title: const Text('Copier ma sauvegarde'),
                    subtitle:
                        const Text('Copie toutes vos données sous forme de texte'),
                    onTap: () => _copyBackup(context),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.restore_outlined),
                    title: const Text('Restaurer une sauvegarde'),
                    subtitle: const Text('Remplace les données actuelles'),
                    onTap: () => _restore(context),
                  ),
                ],
              ),
            ),
            _title(context, 'À PROPOS'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(0xFF0B2A4A), Color(0xFF1D5C9E)],
                            ),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Icon(Icons.account_balance_wallet,
                              color: Colors.white),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(kAppName,
                                  style: tt.titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w700)),
                              Text('Version $kVersion',
                                  style: tt.bodyMedium
                                      ?.copyWith(color: cs.onSurfaceVariant)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const Divider(),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Icon(Icons.verified_outlined, color: cs.primary),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              style: tt.bodyLarge,
                              children: [
                                const TextSpan(text: 'Conçu et développé par '),
                                TextSpan(
                                  text: kCreator,
                                  style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: cs.primary),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text('© 2026 $kCreator. Tous droits réservés.',
                        style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
              child: Text(
                'Toutes vos données restent sur ce téléphone. Aucune connexion Internet n’est utilisée.',
                style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReminderDialog extends StatefulWidget {
  const _ReminderDialog({required this.initial});
  final int initial;

  @override
  State<_ReminderDialog> createState() => _ReminderDialogState();
}

class _ReminderDialogState extends State<_ReminderDialog> {
  late bool _on;
  late double _day;

  @override
  void initState() {
    super.initState();
    _on = widget.initial > 0;
    _day = widget.initial > 0 ? widget.initial.toDouble() : 1;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Rappel des versements'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Activer le rappel'),
            value: _on,
            onChanged: (v) => setState(() => _on = v),
          ),
          if (_on) ...[
            Text('À partir du ${_day.round()} du mois'),
            Slider(
              min: 1,
              max: 28,
              divisions: 27,
              value: _day,
              label: '${_day.round()}',
              onChanged: (v) => setState(() => _day = v),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annuler')),
        FilledButton(
          onPressed: () => Navigator.pop(context, _on ? _day.round() : 0),
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }
}

class _RestoreDialog extends StatefulWidget {
  const _RestoreDialog({required this.store});
  final BudgetStore store;

  @override
  State<_RestoreDialog> createState() => _RestoreDialogState();
}

class _RestoreDialogState extends State<_RestoreDialog> {
  final _c = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text != null) {
      setState(() {
        _c.text = data!.text!;
        _error = null;
      });
    }
  }

  Future<void> _restore() async {
    final text = _c.text.trim();
    if (text.isEmpty) {
      setState(() => _error = 'Collez d’abord votre sauvegarde');
      return;
    }
    final ok = await _confirm(
      context,
      title: 'Remplacer les données ?',
      message:
          'Vos revenus, charges, dépenses, crédits, livrets et historique actuels seront remplacés par la sauvegarde.',
      action: 'Restaurer',
    );
    if (!ok || !mounted) return;
    if (widget.store.importBackup(text)) {
      Navigator.pop(context, true);
    } else {
      setState(() => _error = 'Sauvegarde invalide ou incomplète');
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Restaurer une sauvegarde'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Collez ici le texte de votre sauvegarde.'),
            const SizedBox(height: 12),
            TextField(
              controller: _c,
              minLines: 4,
              maxLines: 6,
              decoration: InputDecoration(
                hintText: '{"version":4,…',
                errorText: _error,
              ),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: _paste,
              icon: const Icon(Icons.paste),
              label: const Text('Coller depuis le presse-papiers'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annuler')),
        FilledButton(onPressed: _restore, child: const Text('Restaurer')),
      ],
    );
  }
}
