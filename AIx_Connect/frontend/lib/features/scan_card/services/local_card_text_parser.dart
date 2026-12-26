import '../data/models/scan_card_models.dart';

class LocalCardTextParser {
  LocalCardTextParser._();

  static final RegExp _emailRe = RegExp(
    r'[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}',
  );
  static final RegExp _urlRe = RegExp(
    r'(?:https?://)?(?:www\.)?[A-Za-z0-9\-]+(?:\.[A-Za-z0-9\-]+)*\.[A-Za-z]{2,}(?:/[^\s,;]*)?',
    caseSensitive: false,
  );
  static final RegExp _phoneRe = RegExp(
    r'(?:\+?\d{1,3}[\s.\-]?)?(?:\(?\d{2,5}\)?[\s.\-]?)?\d{3,5}[\s.\-]?\d{3,5}',
  );
  static final RegExp _postalCodeCaptureRe = RegExp(r'\b(\d{5,6})\b');
  static final RegExp _pinStripRe = RegExp(r'[-\s]*\b\d{5,6}\b');
  static final RegExp _plotExplicitRe = RegExp(
    r'\b(plot|pl|shed|shop|flat|office|unit|gala|survey|suite|block)'
    r'\s*(?:no\.?|number|#|:|-)?\s*([A-Za-z0-9][A-Za-z0-9\-/]{0,19})\b',
    caseSensitive: false,
  );
  static final RegExp _leadingUnitRe = RegExp(
    r'^([A-Za-z]{0,3}-?\d{1,5}[A-Za-z0-9/\-]{0,6})$',
  );
  static final RegExp _landmarkRe = RegExp(
    r'^(?:opp\.?|opposite|near|nr\.?|behind|beside|above|below|b/h)\b',
    caseSensitive: false,
  );
  static final RegExp _alphaWordRe = RegExp(r"^[A-Za-z.\-']+$");
  static final RegExp _digitsOnlyRe = RegExp(r'\d');

  static const Set<String> _validTlds = {
    'com', 'in', 'org', 'net', 'co', 'io', 'ai', 'info', 'biz', 'edu', 'gov',
    'me', 'us', 'uk', 'dev', 'app', 'xyz', 'tech', 'online', 'store', 'site',
    'cloud', 'pro', 'agency', 'studio', 'solutions', 'digital', 'name',
  };

  static const List<String> _designationKeywords = [
    'ceo',
    'cto',
    'cfo',
    'coo',
    'founder',
    'co-founder',
    'director',
    'manager',
    'engineer',
    'developer',
    'architect',
    'consultant',
    'partner',
    'president',
    'vice president',
    'vp',
    'head',
    'lead',
    'designer',
    'analyst',
    'officer',
    'coordinator',
    'specialist',
    'executive',
    'owner',
    'proprietor',
    'advocate',
    'doctor',
    'dr.',
    'professor',
    'sales',
    'marketing',
    'entrepreneur',
    'business owner',
    'businessman',
    'industrialist',
    'trader',
    'manufacturer',
    'exporter',
    'importer',
    'dealer',
    'distributor',
    'contractor',
    'freelancer',
    'advisor',
    'broker',
  ];

  static const List<String> _companyKeywords = [
    'pvt',
    'ltd',
    'limited',
    'llc',
    'inc',
    'corp',
    'llp',
    'solutions',
    'technologies',
    'technology',
    'tech',
    'systems',
    'group',
    'enterprises',
    'enterprise',
    'studio',
    'labs',
    'agency',
    'associates',
    'consultancy',
    'consulting',
    'services',
    'industries',
    'ventures',
    'digital',
    'connect',
    'matrix',
    'infotech',
    'software',
    'works',
    'traders',
    'exports',
    'imports',
    'pharma',
    'textiles',
    'plastics',
    'engineering',
    'furniture',
    'furnitures',
    'hardware',
    'electronics',
    'jewellers',
    'builders',
    'developers',
    'motors',
    'automobiles',
    'logistics',
    'hospitality',
    'foods',
  ];

  static const List<String> _strongCompanySuffixes = [
    'pvt',
    'ltd',
    'limited',
    'llc',
    'inc',
    'corp',
    'llp',
    'enterprises',
    'industries',
    'furniture',
    'furnitures',
    'solutions',
    'technologies',
    'associates',
    'consultancy',
    'traders',
    'exports',
    'imports',
    'builders',
    'developers',
  ];

  static const List<String> _addressKeywords = [
    'road',
    'rd',
    'street',
    'st',
    'ave',
    'avenue',
    'floor',
    'flr',
    'suite',
    'plot',
    'shop',
    'flat',
    'shed',
    'gala',
    'survey',
    'sector',
    'block',
    'phase',
    'part',
    'nagar',
    'village',
    'society',
    'residency',
    'apartments',
    'arcade',
    'park',
    'plaza',
    'tower',
    'building',
    'bldg',
    'complex',
    'near',
    'opp',
    'opposite',
    'dist',
    'pin',
    'gidc',
    'estate',
    'marg',
    'chowk',
    'highway',
    'circle',
    'cross',
    'lane',
    'ahmedabad',
    'surat',
    'vadodara',
    'rajkot',
    'gandhinagar',
    'mumbai',
    'pune',
    'delhi',
    'noida',
    'gurugram',
    'gurgaon',
    'bengaluru',
    'bangalore',
    'hyderabad',
    'chennai',
    'kolkata',
    'jaipur',
    'indore',
    'chandigarh',
    'lucknow',
    'nagpur',
    'india',
    'usa',
    'uk',
  ];

  static const Set<String> _ignoredAreaTokens = {
    'india',
    'usa',
    'uk',
    'united states',
    'u.s.a',
    'u.k',
  };

  static const Set<String> _stateTokens = {
    'gujarat',
    'maharashtra',
    'rajasthan',
    'karnataka',
    'delhi',
    'tamil nadu',
    'uttar pradesh',
    'madhya pradesh',
    'telangana',
    'andhra pradesh',
    'kerala',
    'punjab',
    'haryana',
    'west bengal',
    'bihar',
    'odisha',
    'goa',
  };

  static String _splitCamelCase(String text) {
    var spaced = text.replaceAllMapped(
      RegExp(r'(?<=[a-z])(?=[A-Z])'),
      (_) => ' ',
    );
    spaced = spaced.replaceAllMapped(
      RegExp(r',(?=\S)'),
      (_) => ', ',
    );
    return spaced.trim().split(RegExp(r'\s+')).join(' ');
  }

  static bool _isValidWebsiteCandidate(String candidate) {
    final lower = candidate.toLowerCase();
    if (lower.startsWith('http://') ||
        lower.startsWith('https://') ||
        lower.startsWith('www.')) {
      return true;
    }
    final host = lower.split('/').first;
    if (!host.contains('.')) return false;
    final tld = host.split('.').last;
    return _validTlds.contains(tld);
  }

  static bool _containsKeyword(String lowerLine, String keyword) {
    return RegExp(
      '\\b${RegExp.escape(keyword)}\\b',
      caseSensitive: false,
    ).hasMatch(lowerLine);
  }

  static List<String> _splitAddressSegments(String address) {
    var normalized = _splitCamelCase(address.replaceAll('\n', ', '));
    normalized = normalized.replaceAllMapped(
      RegExp(
        r'(?<!\bOpp)(?<!\bNo)(?<!\bSt)(?<!\bRd)(?<!\bDr)(?<!\bNr)\.\s+',
        caseSensitive: false,
      ),
      (_) => ', ',
    );
    return normalized
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }

  static String _trimEdgePunct(String input) {
    return input.replaceAll(RegExp(r'^[\s,.\-]+|[\s,.\-]+$'), '');
  }

  static ({String area, String plotNo}) extractPlotAndArea(String address) {
    final cleanedAddress = _splitCamelCase(address.replaceAll('\n', ', '));
    if (cleanedAddress.isEmpty) return (area: '', plotNo: '');

    final rawSegments = _splitAddressSegments(cleanedAddress);
    var plotNo = '';
    var area = '';

    final explicit = _plotExplicitRe.firstMatch(cleanedAddress);
    if (explicit != null) {
      var keyword = explicit.group(1)!.trim();
      if (keyword.toLowerCase() == 'pl') {
        keyword = 'Plot';
      } else {
        keyword =
            '${keyword[0].toUpperCase()}${keyword.substring(1).toLowerCase()}';
      }
      final value = explicit.group(2)!.trim().replaceAll(RegExp(r'[.,]+$'), '');
      plotNo = '$keyword $value';
    } else {
      for (final seg in rawSegments) {
        final token = seg.trim();
        if (_leadingUnitRe.hasMatch(token) &&
            !RegExp(r'^\d{5,6}$').hasMatch(token)) {
          plotNo = token;
          break;
        }
      }
    }

    final meaningful = <String>[];
    final plotLower = plotNo.toLowerCase();
    for (final seg in rawSegments) {
      final noPin = _trimEdgePunct(seg.replaceAll(_pinStripRe, ''));
      if (noPin.isEmpty) continue;
      final noPinLower = noPin.toLowerCase();
      if (_ignoredAreaTokens.contains(noPinLower) ||
          _stateTokens.contains(noPinLower)) {
        continue;
      }
      if (plotNo.isNotEmpty &&
          (noPinLower == plotLower || plotLower.contains(noPinLower))) {
        continue;
      }
      if (_landmarkRe.hasMatch(noPin)) continue;

      final fullPlot = _plotExplicitRe.firstMatch(noPin);
      if (fullPlot != null && fullPlot.group(0) == noPin) continue;

      final strippedPlot = _trimEdgePunct(noPin.replaceAll(_plotExplicitRe, ''));
      final candidate = strippedPlot.isNotEmpty ? strippedPlot : noPin;
      final candLower = candidate.toLowerCase();
      if (candidate.isNotEmpty &&
          !_ignoredAreaTokens.contains(candLower) &&
          !_stateTokens.contains(candLower)) {
        meaningful.add(candidate);
      }
    }

    if (meaningful.length >= 2) {
      area = meaningful.sublist(meaningful.length - 2).join(', ');
    } else if (meaningful.length == 1) {
      area = meaningful.first;
    }

    return (area: area, plotNo: plotNo);
  }

  static bool isLikelyBusinessCard(List<String> rawLines) {
    final lines = rawLines
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.length < 2 || lines.length > 45) return false;

    bool hasContactSignal = false;
    int structureSignals = 0;

    for (final raw in lines) {
      final emailNorm = raw.replaceAll(RegExp(r'\s*@\s*'), '@');
      if (_emailRe.hasMatch(emailNorm)) {
        hasContactSignal = true;
        break;
      }
      if (_urlRe.allMatches(emailNorm).any((m) {
        final cand = m.group(0) ?? '';
        return !cand.contains('@') && _isValidWebsiteCandidate(cand);
      })) {
        hasContactSignal = true;
        break;
      }
      for (final m in _phoneRe.allMatches(raw)) {
        final digits = (m.group(0) ?? '').replaceAll(RegExp(r'\D'), '');
        if (digits.length >= 7 && digits.length <= 15) {
          hasContactSignal = true;
          break;
        }
      }
      if (hasContactSignal) break;

      final lower = _splitCamelCase(raw).toLowerCase();
      if (_designationKeywords.any((kw) => _containsKeyword(lower, kw)) ||
          _companyKeywords.any((kw) => _containsKeyword(lower, kw)) ||
          _addressKeywords.any((kw) => _containsKeyword(lower, kw))) {
        structureSignals++;
      }
    }

    return hasContactSignal || structureSignals >= 2;
  }

  static ScanCardExtractResult parse({
    required List<String> frontLines,
    List<String> backLines = const [],
  }) {
    final allLines = <String>[...frontLines, ...backLines];

    final emails = <String>[];
    final seenEmails = <String>{};
    final websites = <String>[];
    final seenWebsites = <String>{};
    final phones = <String>[];
    final seenPhoneDigits = <String>{};
    final remainingLines = <String>[];

    for (final raw in allLines) {
      var cleanedLine = raw.trim().split(RegExp(r'\s+')).join(' ');
      if (cleanedLine.isEmpty) continue;

      // Normalize accidental OCR spaces around '@' in email addresses
      final emailNormalized = cleanedLine.replaceAll(RegExp(r'\s*@\s*'), '@');
      var lineConsumed = false;

      for (final match in _emailRe.allMatches(emailNormalized)) {
        final email = match.group(0)!.toLowerCase();
        if (seenEmails.add(email)) {
          emails.add(email);
        }
        lineConsumed = true;
      }

      final lineWithoutEmails = emailNormalized.replaceAll(_emailRe, ' ');
      for (final match in _urlRe.allMatches(lineWithoutEmails)) {
        final candidate =
            match.group(0)!.replaceAll(RegExp(r'[.,;)]+$'), '');
        if (candidate.contains('@') || candidate.length < 4) continue;
        if (!_isValidWebsiteCandidate(candidate)) continue;

        final lower = candidate.toLowerCase();
        final normalizedKey = lower.startsWith('http://') ||
                lower.startsWith('https://')
            ? lower.split('://').last.replaceFirst(RegExp(r'^www\.'), '')
            : lower.replaceFirst(RegExp(r'^www\.'), '');
        if (seenWebsites.add(normalizedKey)) {
          websites.add(candidate);
        }
        lineConsumed = true;
      }

      for (final match in _phoneRe.allMatches(cleanedLine)) {
        final candidate = match.group(0)!.trim();
        final digits = candidate.replaceAll(RegExp(r'\D'), '');
        if (digits.length >= 7 && digits.length <= 15) {
          // Deduplicate by last 10 digits so +91 9876543210 and 9876543210 aren't duplicated
          final dedupKey =
              digits.length > 10 ? digits.substring(digits.length - 10) : digits;
          if (seenPhoneDigits.add(dedupKey)) {
            phones.add(candidate);
          }
          lineConsumed = true;
        }
      }

      if (!lineConsumed) {
        remainingLines.add(cleanedLine);
      }
    }

    var designation = '';
    var company = '';
    var fullName = '';
    final addressParts = <String>[];
    final otherParts = <String>[];
    final unmatchedLines = <String>[];
    var inAddressBlock = false;
    var expectCompanyNext = false;

    for (final line in remainingLines) {
      var normalizedLine = _splitCamelCase(line);
      var lower = normalizedLine.toLowerCase();

      // Handle explicit label prefixes like "Address:" or "Deputed at:"
      if (RegExp(r'^address\s*[:\-]?\s*$', caseSensitive: false)
          .hasMatch(normalizedLine)) {
        inAddressBlock = true;
        expectCompanyNext = false;
        continue;
      }
      if (RegExp(r'^address\s*[:\-]\s*', caseSensitive: false)
          .hasMatch(normalizedLine)) {
        inAddressBlock = true;
        expectCompanyNext = false;
        normalizedLine = normalizedLine
            .replaceFirst(RegExp(r'^address\s*[:\-]\s*', caseSensitive: false), '')
            .trim();
        lower = normalizedLine.toLowerCase();
        if (normalizedLine.isEmpty) continue;
      }

      if (RegExp(r'^(?:deputed\s+at|company|organization|org)\s*[:\-]?\s*$',
              caseSensitive: false)
          .hasMatch(normalizedLine)) {
        expectCompanyNext = true;
        inAddressBlock = false;
        continue;
      }
      if (RegExp(r'^(?:deputed\s+at|company|organization|org)\s*[:\-]\s*',
              caseSensitive: false)
          .hasMatch(normalizedLine)) {
        normalizedLine = normalizedLine
            .replaceFirst(
              RegExp(r'^(?:deputed\s+at|company|organization|org)\s*[:\-]\s*',
                  caseSensitive: false),
              '',
            )
            .trim();
        if (normalizedLine.isNotEmpty) {
          company = normalizedLine;
        }
        expectCompanyNext = false;
        inAddressBlock = false;
        continue;
      }

      if (expectCompanyNext) {
        company = normalizedLine;
        expectCompanyNext = false;
        continue;
      }

      final hasStrongCompany =
          _strongCompanySuffixes.any((kw) => _containsKeyword(lower, kw));
      if (hasStrongCompany) {
        inAddressBlock = false;
        final cleanedCompany = normalizedLine.replaceAll(RegExp(r'[,.\s]+$'), '');
        if (company.isEmpty || cleanedCompany.length > company.length) {
          company = cleanedCompany;
        }
        continue;
      }

      // Never treat lines containing '@' as address lines
      if (normalizedLine.contains('@')) {
        continue;
      }

      final hasAddressKw =
          _addressKeywords.any((kw) => _containsKeyword(lower, kw)) ||
          RegExp(r'\boffice\s*(?:no\.?|number|#|:|-|\d)', caseSensitive: false)
              .hasMatch(normalizedLine);
      final hasStateKw = _stateTokens.any((st) => _containsKeyword(lower, st));
      final hasPostalCode = _postalCodeCaptureRe.hasMatch(normalizedLine);

      if (inAddressBlock || hasAddressKw || hasStateKw || hasPostalCode) {
        inAddressBlock = true;
        final cleanedAddr =
            normalizedLine.replaceAll(RegExp(r',+$'), '').trim();
        if (cleanedAddr.isNotEmpty && !addressParts.contains(cleanedAddr)) {
          addressParts.add(cleanedAddr);
        }
        continue;
      }

      if (designation.isEmpty &&
          _designationKeywords.any((kw) => _containsKeyword(lower, kw))) {
        designation = normalizedLine;
        continue;
      }

      if (_companyKeywords.any((kw) => _containsKeyword(lower, kw))) {
        // Prefer fuller/longer company name over a short fragment (e.g. "Tata Tele Business Services" > "Business Services")
        if (company.isEmpty ||
            (normalizedLine.length > company.length &&
                normalizedLine.toLowerCase().contains(company.toLowerCase()))) {
          company = normalizedLine;
        }
        continue;
      }

      final words = normalizedLine
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .toList();
      final alphaWords =
          words.where((w) => _alphaWordRe.hasMatch(w)).toList();

      final hasAllCapsBrandWord = words.any(
        (w) => w.length >= 3 && w == w.toUpperCase() && w != w.toLowerCase(),
      );

      if (words.length >= 2 &&
          words.length <= 4 &&
          alphaWords.length == words.length &&
          !_digitsOnlyRe.hasMatch(normalizedLine)) {
        if (fullName.isEmpty && !hasAllCapsBrandWord) {
          fullName = normalizedLine;
          continue;
        }
      }

      if (!unmatchedLines.contains(normalizedLine)) {
        unmatchedLines.add(normalizedLine);
      }
    }

    final joinedAddress = addressParts.join(', ');
    final joinedAddressLower = joinedAddress.toLowerCase();

    for (final line in unmatchedLines) {
      if (joinedAddressLower.isNotEmpty &&
          joinedAddressLower.contains(line.toLowerCase())) {
        continue;
      }
      final words = line.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
      if (fullName.isEmpty &&
          company.isNotEmpty &&
          words.length == 1 &&
          _alphaWordRe.hasMatch(words.first) &&
          words.first.length >= 2 &&
          !_digitsOnlyRe.hasMatch(line)) {
        fullName = line;
        continue;
      }
      if (company.isEmpty &&
          line.length <= 45 &&
          !_digitsOnlyRe.hasMatch(line)) {
        company = line;
        continue;
      }
      if (!otherParts.contains(line)) {
        otherParts.add(line);
      }
    }

    if (fullName.isEmpty && company.isNotEmpty) {
      fullName = company;
    }

    final loc = extractPlotAndArea(joinedAddress);

    return ScanCardExtractResult(
      fullName: fullName,
      company: company,
      designation: designation,
      phoneNumbers: phones,
      email: emails.isNotEmpty ? emails.first : '',
      website: websites.isNotEmpty ? websites.first : '',
      address: joinedAddress,
      otherInfo: otherParts.join('\n'),
      area: loc.area,
      plotNo: loc.plotNo,
      rawFrontText: frontLines.join('\n'),
      rawBackText: backLines.join('\n'),
    );
  }
}
