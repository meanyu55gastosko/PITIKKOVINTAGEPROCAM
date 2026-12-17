import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:gallery_saver_plus/gallery_saver.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

late List<CameraDescription> cameras;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarIconBrightness: Brightness.light,
  ));

  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
  ]);

  try {
    cameras = await availableCameras();
  } catch (_) {
    cameras = [];
  }

  runApp(const PitikKoApp());
}

class PitikKoApp extends StatelessWidget {
  const PitikKoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Pitik Ko: Vintage & Pro Cam',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF121212),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF1E1E1E),
          systemOverlayStyle: SystemUiOverlayStyle(
            statusBarIconBrightness: Brightness.light,
            systemNavigationBarIconBrightness: Brightness.light,
          ),
        ),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFFFD700),
          secondary: Color(0xFFE09F3E),
        ),
      ),
      home: const SplashScreen(),
    );
  }
}

// ============================================================================
// 1. SPLASH SCREEN
// ============================================================================
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashState();
}

class _SplashState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _scale, _glow;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1200))
      ..repeat(reverse: true);
    _scale = Tween<double>(begin: 0.9, end: 1.15)
        .animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut));
    _glow = Tween<double>(begin: 25, end: 70)
        .animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut));

    _navigateToNext();
  }

  Future<void> _navigateToNext() async {
    await Future.delayed(const Duration(milliseconds: 2200));
    if (!mounted) return;

    const secureStorage = FlutterSecureStorage();
    String? savedPin = await secureStorage.read(key: 'user_pincode');

    if (!mounted) return;
    if (savedPin == null || savedPin.isEmpty) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (context) => const RegistrationScreen()),
      );
    } else {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (context) => const PinCodeScreen(isRegistration: false),
        ),
      );
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      body: Center(
        child: AnimatedBuilder(
          animation: _ctrl,
          builder: (context, child) => Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Transform.scale(
                scale: _scale.value,
                child: Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                          color: const Color(0xFFFFD700).withValues(alpha: 0.8),
                          blurRadius: _glow.value,
                          spreadRadius: 5),
                      BoxShadow(
                          color: const Color(0xFFFFD700).withValues(alpha: 0.4),
                          blurRadius: _glow.value * 1.8,
                          spreadRadius: 15)
                    ],
                  ),
                  child: Image.asset(
                    'assets/icon.png',
                    width: 130,
                    height: 130,
                    errorBuilder: (context, error, stackTrace) => const Icon(
                      Icons.camera_alt_rounded,
                      color: Color(0xFFFFD700),
                      size: 110,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 30),
              const Text('PITIK KO',
                  style: TextStyle(
                      color: Color(0xFFFFD700),
                      fontSize: 28,
                      letterSpacing: 2.0,
                      fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              const Text('VINTAGE & PRO CAM • by RAS Mobilelabs',
                  style: TextStyle(
                      color: Colors.white38, fontSize: 12, letterSpacing: 0.5)),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// 2. REGISTRATION & PIN CODE VAULT LOCK
// ============================================================================
class RegistrationScreen extends StatelessWidget {
  const RegistrationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const PinCodeScreen(isRegistration: true);
  }
}

class PinCodeScreen extends StatefulWidget {
  final bool isRegistration;
  const PinCodeScreen({super.key, required this.isRegistration});

  @override
  State<PinCodeScreen> createState() => _PinCodeScreenState();
}

class _PinCodeScreenState extends State<PinCodeScreen> {
  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage();
  final TextEditingController _pinController = TextEditingController();
  final TextEditingController _answerController = TextEditingController();

  String _savedPin = "";
  String _errorText = "";
  bool _isRecovering = false;
  bool _isUpdatingPin = false;
  String _currentLocale = "en";
  String _selectedQuestionKey = 'q_pet';
  int _failedAttempts = 0;
  final int _maxAttempts = 3;

  final Map<String, Map<String, String>> _pinLocalization = {
    'en': {
      'set_pin': 'SET YOUR VAULT PIN',
      'enter_pin': 'ENTER YOUR VAULT PIN',
      'pin_len_err': 'PIN code must be 4 digits.',
      'pin_success': 'Your PIN has been successfully updated!',
      'security_title': '🔒 SECURITY QUESTION',
      'security_question': 'Choose a security question:',
      'q_pet': 'What is the name of your first Pet?',
      'q_color': 'What is your favorite color?',
      'q_food': 'What is your favorite food?',
      'security_hint': 'Your answer here...',
      'btn_save': 'SAVE',
      'recover_title': 'RECOVER PIN CODE',
      'max_attempts': '🔒 Attempts exhausted! Here is the recovery layer.',
      'wrong_pin': 'Wrong PIN Code! ({left}/{max} attempts left)',
      'reg_info':
          'This PIN protects your private Pitik Ko vintage photos & vault.',
      'lock_info': 'Enter your 4-digit code to unlock camera & vault.',
      'type_ans': 'Type your answer...',
      'correct_ans': 'Correct answer! Please set a new PIN.',
      'wrong_ans': 'Wrong answer! Think carefully.',
      'btn_verify': 'VERIFY ANSWER',
      'btn_confirm': 'CONFIRM & SAVE',
      'btn_unlock': 'UNLOCK STUDIO',
      'forgot_pin': 'Forgot PIN Code?',
      'back_lock': 'Back to Lock Screen',
    },
    'tl': {
      'set_pin': 'MAG-SET NG VAULT PINCODE',
      'enter_pin': 'I-ENTER ANG IYONG PINCODE',
      'pin_len_err': 'Dapat ay may 4-digits ang PIN code.',
      'pin_success': 'Matagumpay na na-update ang iyong PIN!',
      'security_title': '🔒 TANONG PANGSEGURIDAD',
      'security_question': 'Pumili ng tanong pangseguridad:',
      'q_pet': 'Ano ang pangalan ng iyong unang alagang hayop (Pet)?',
      'q_color': 'Ano ang paborito mong kulay?',
      'q_food': 'Ano ang paborito mong pagkain?',
      'security_hint': 'Sagot mo dito...',
      'btn_save': 'I-SAVE',
      'recover_title': 'IREKOBER ANG PIN CODE',
      'max_attempts': '🔒 Naubos na ang attempts mo! Heto ang recovery layer.',
      'wrong_pin': 'Maling PIN Code! ({left}/{max} attempts left)',
      'reg_info':
          'Poprotektahan ng PIN na ito ang iyong mga pribadong litrato sa Pitik Ko.',
      'lock_info': 'Ipasok ang iyong 4-digit code para mabuksan ang camera.',
      'type_ans': 'I-type ang iyong sagot...',
      'correct_ans': 'Tama ang sagot mo! Mag-set ka na ng bagong PIN.',
      'wrong_ans': 'Maling sagot! Isiping mabuti.',
      'btn_verify': 'I-VERIFY ANG SAGOT',
      'btn_confirm': 'I-CONFIRM AT I-SAVE',
      'btn_unlock': 'BUKSAN ANG CAMERA',
      'forgot_pin': 'Nakalimutan ang PIN Code?',
      'back_lock': 'Bumalik sa Lock Screen',
    },
  };

  String _getTxt(String key) => _pinLocalization[_currentLocale]?[key] ?? key;

  @override
  void initState() {
    super.initState();
    _loadSavedPinAndLocale();
  }

  @override
  void dispose() {
    _pinController.dispose();
    _answerController.dispose();
    super.dispose();
  }

  Future<void> _loadSavedPinAndLocale() async {
    final prefs = await SharedPreferences.getInstance();
    String deviceLanguage =
        PlatformDispatcher.instance.locale.languageCode.toLowerCase();
    String defaultLocale =
        (deviceLanguage == 'tl' || deviceLanguage == 'fil') ? 'tl' : 'en';
    String? securePin = await _secureStorage.read(key: 'user_pincode');
    setState(() {
      _savedPin = securePin ?? "";
      _selectedQuestionKey =
          prefs.getString('security_question_key') ?? 'q_pet';
      _currentLocale = prefs.getString('app_lang_locale') ?? defaultLocale;
    });
  }

  void _openMainStudio() {
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (context) => const PitikMainHomeScreen()),
    );
  }

  Future _handlePinSubmit(String pin) async {
    if (pin.length < 4) {
      setState(() => _errorText = _getTxt('pin_len_err'));
      return;
    }
    if (_isUpdatingPin) {
      await _secureStorage.write(key: 'user_pincode', value: pin);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_getTxt('pin_success'))),
        );
        _openMainStudio();
      }
    } else if (widget.isRegistration) {
      _showSecurityQuestionSetupDialog(pin);
    } else {
      if (pin == _savedPin) {
        setState(() => _failedAttempts = 0);
        if (mounted) _openMainStudio();
      } else {
        setState(() {
          _failedAttempts++;
          _pinController.clear();
          if (_failedAttempts >= _maxAttempts) {
            _isRecovering = true;
            _errorText = _getTxt('max_attempts');
          } else {
            int natitira = _maxAttempts - _failedAttempts;
            _errorText = _getTxt('wrong_pin')
                .replaceAll('{left}', natitira.toString())
                .replaceAll('{max}', _maxAttempts.toString());
          }
        });
      }
    }
  }

  void _showSecurityQuestionSetupDialog(String targetPin) {
    String internalErrorText = "";
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF1E1E1E),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(_getTxt('security_title'),
              style: const TextStyle(
                  fontSize: 16,
                  color: Color(0xFFFFD700),
                  fontWeight: FontWeight.bold)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_getTxt('security_question'),
                  style: const TextStyle(fontSize: 12, color: Colors.white54)),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFF252525),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.white10),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton(
                    value: _selectedQuestionKey,
                    dropdownColor: const Color(0xFF1E1E1E),
                    isExpanded: true,
                    onChanged: (String? newValue) {
                      if (newValue != null) {
                        setDialogState(() => _selectedQuestionKey = newValue);
                      }
                    },
                    items: [
                      DropdownMenuItem(
                          value: 'q_pet',
                          child: Text(_getTxt('q_pet'),
                              style: const TextStyle(
                                  fontSize: 13, color: Colors.white))),
                      DropdownMenuItem(
                          value: 'q_color',
                          child: Text(_getTxt('q_color'),
                              style: const TextStyle(
                                  fontSize: 13, color: Colors.white))),
                      DropdownMenuItem(
                          value: 'q_food',
                          child: Text(_getTxt('q_food'),
                              style: const TextStyle(
                                  fontSize: 13, color: Colors.white))),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _answerController,
                textCapitalization: TextCapitalization.words,
                style: const TextStyle(color: Colors.white),
                onChanged: (val) {
                  if (internalErrorText.isNotEmpty) {
                    setDialogState(() => internalErrorText = "");
                  }
                },
                decoration: InputDecoration(
                    hintText: _getTxt('security_hint'),
                    hintStyle: const TextStyle(color: Colors.white30)),
              ),
              if (internalErrorText.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(internalErrorText,
                    style: const TextStyle(
                        color: Colors.redAccent,
                        fontSize: 12,
                        fontWeight: FontWeight.bold)),
              ],
            ],
          ),
          actions: [
            ElevatedButton(
              onPressed: () async {
                if (_answerController.text.trim().isEmpty) {
                  setDialogState(() {
                    internalErrorText = _currentLocale == 'en'
                        ? "Please enter your answer before saving!"
                        : "Pakilagay ang iyong sagot bago i-save!";
                  });
                  return;
                }
                final prefs = await SharedPreferences.getInstance();
                await _secureStorage.write(
                    key: 'user_pincode', value: targetPin.trim());
                await _secureStorage.write(
                    key: 'security_answer',
                    value: _answerController.text.trim().toLowerCase());
                await prefs.setString(
                    'security_question_key', _selectedQuestionKey);
                if (!mounted) return;
                if (dialogContext.mounted) Navigator.pop(dialogContext);
                _answerController.clear();
                _openMainStudio();
              },
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFFFD700),
                  foregroundColor: Colors.black),
              child: Text(_getTxt('btn_save'),
                  style: const TextStyle(fontWeight: FontWeight.bold)),
            )
          ],
        ),
      ),
    );
  }

  Future _handleRecoverySubmit() async {
    String? savedAnswer = await _secureStorage.read(key: 'security_answer');
    String inputAnswer = _answerController.text.trim().toLowerCase();
    if (savedAnswer != null &&
        savedAnswer.isNotEmpty &&
        inputAnswer == savedAnswer.trim().toLowerCase()) {
      setState(() {
        _isRecovering = false;
        _isUpdatingPin = true;
        _failedAttempts = 0;
        _errorText = "";
        _pinController.clear();
        _answerController.clear();
      });
      await _secureStorage.delete(key: 'user_pincode');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(_getTxt('correct_ans')),
              backgroundColor: Colors.green),
        );
      }
    } else {
      setState(() {
        _errorText = _getTxt('wrong_ans');
        _answerController.clear();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    String currentTitle =
        widget.isRegistration ? _getTxt('set_pin') : _getTxt('enter_pin');
    if (_isUpdatingPin) currentTitle = _getTxt('set_pin');
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  _isRecovering
                      ? Icons.help_outline_rounded
                      : ((widget.isRegistration || _isUpdatingPin)
                          ? Icons.lock_open_rounded
                          : Icons.lock_outline_rounded),
                  size: 80,
                  color: const Color(0xFFFFD700),
                ),
                const SizedBox(height: 24),
                Text(
                  _isRecovering ? _getTxt('recover_title') : currentTitle,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: Colors.white),
                ),
                const SizedBox(height: 12),
                Text(
                  _isRecovering
                      ? "${_currentLocale == 'en' ? 'Answer the question below:' : 'Sagutin ang tanong sa ibaba:'}\n${_getTxt(_selectedQuestionKey)}"
                      : ((widget.isRegistration || _isUpdatingPin)
                          ? _getTxt('reg_info')
                          : _getTxt('lock_info')),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 13, color: Colors.white54),
                ),
                const SizedBox(height: 32),
                if (!_isRecovering)
                  SizedBox(
                    width: 200,
                    child: TextField(
                      controller: _pinController,
                      keyboardType: TextInputType.number,
                      obscureText: true,
                      textAlign: TextAlign.center,
                      maxLength: 4,
                      style: const TextStyle(
                          fontSize: 28,
                          letterSpacing: 20,
                          color: Color(0xFFFFD700)),
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                        counterText: "",
                        hintText: "••••",
                        hintStyle: const TextStyle(
                            color: Colors.white24, letterSpacing: 8),
                        enabledBorder: UnderlineInputBorder(
                          borderSide: BorderSide(
                              color: Colors.white.withValues(alpha: 0.2)),
                        ),
                        focusedBorder: const UnderlineInputBorder(
                          borderSide: BorderSide(color: Color(0xFFFFD700)),
                        ),
                      ),
                      onChanged: (val) {
                        if (val.length == 4) _handlePinSubmit(val);
                      },
                    ),
                  )
                else
                  SizedBox(
                    width: 260,
                    child: TextField(
                      controller: _answerController,
                      textCapitalization: TextCapitalization.words,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 18, color: Colors.white),
                      decoration: InputDecoration(
                        hintText: _getTxt('type_ans'),
                        hintStyle: const TextStyle(
                            color: Colors.white24, fontSize: 14),
                        enabledBorder: const UnderlineInputBorder(
                            borderSide:
                                BorderSide(color: Colors.white30, width: 2)),
                        focusedBorder: const UnderlineInputBorder(
                            borderSide:
                                BorderSide(color: Color(0xFFFFD700), width: 2)),
                      ),
                    ),
                  ),
                if (_errorText.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(_errorText,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: Colors.redAccent,
                          fontSize: 13,
                          fontWeight: FontWeight.w600)),
                ],
                const SizedBox(height: 40),
                ElevatedButton(
                  onPressed: () => _isRecovering
                      ? _handleRecoverySubmit()
                      : _handlePinSubmit(_pinController.text),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFFFD700),
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 40, vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(30)),
                  ),
                  child: Text(
                    _isRecovering
                        ? _getTxt('btn_verify')
                        : ((widget.isRegistration || _isUpdatingPin)
                            ? _getTxt('btn_confirm')
                            : _getTxt('btn_unlock')),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                if (!widget.isRegistration && !_isUpdatingPin) ...[
                  const SizedBox(height: 16),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _isRecovering = !_isRecovering;
                        _errorText = "";
                        _pinController.clear();
                        _answerController.clear();
                      });
                    },
                    child: Text(
                      _isRecovering
                          ? _getTxt('back_lock')
                          : _getTxt('forgot_pin'),
                      style: const TextStyle(
                          color: Colors.white54, fontSize: 12.5),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// 3. DATA MODEL PARA SA VINTAGE SHOT VAULT
// ============================================================================
class VintageShot {
  final String id;
  final String filePath;
  final String filterName;
  final DateTime capturedAt;
  final bool isAiAutoShot;
  VintageShot({
    required this.id,
    required this.filePath,
    required this.filterName,
    required this.capturedAt,
    this.isAiAutoShot = false,
  });
  Map<String, dynamic> toJson() => {
        'id': id,
        'filePath': filePath,
        'filterName': filterName,
        'capturedAt': capturedAt.toIso8601String(),
        'isAiAutoShot': isAiAutoShot,
      };
  factory VintageShot.fromJson(Map<String, dynamic> json) => VintageShot(
        id: json['id'] ?? '',
        filePath: json['filePath'] ?? '',
        filterName: json['filterName'] ?? 'Kodak Gold 400',
        capturedAt:
            DateTime.tryParse(json['capturedAt'] ?? '') ?? DateTime.now(),
        isAiAutoShot: json['isAiAutoShot'] ?? false,
      );
}

// ============================================================================
// 4. MAIN STUDIO SHELL (Gastos Ko Dark-Gold Layout + 4 Bottom Tabs)
// ============================================================================
class PitikMainHomeScreen extends StatefulWidget {
  const PitikMainHomeScreen({super.key});

  @override
  State<PitikMainHomeScreen> createState() => _PitikMainHomeScreenState();
}

class _PitikMainHomeScreenState extends State<PitikMainHomeScreen> {
  int _currentTabIndex = 0;
  List<VintageShot> _savedShots = [];

  @override
  void initState() {
    super.initState();
    _loadVaultShots();
  }

  Future _loadVaultShots() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('pitik_vault_shots');
    if (raw != null) {
      final List decoded = jsonDecode(raw);
      setState(() {
        _savedShots = decoded.map((e) => VintageShot.fromJson(e)).toList();
      });
    }
  }

  Future _addShotToVault(VintageShot shot) async {
    setState(() {
      _savedShots.insert(0, shot);
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'pitik_vault_shots',
      jsonEncode(_savedShots.map((s) => s.toJson()).toList()),
    );
  }

  Future<void> _deleteShotFromVault(VintageShot shot) async {
    try {
      final f = File(shot.filePath);
      if (await f.exists()) await f.delete();
    } catch (_) {}
    setState(() {
      _savedShots.removeWhere((s) => s.id == shot.id);
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'pitik_vault_shots',
      jsonEncode(_savedShots.map((s) => s.toJson()).toList()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<Widget> screens = [
      SmartVintageCameraTab(
        cameras: cameras,
        onShotCaptured: _addShotToVault,
        totalVaultCount: _savedShots.length,
      ),
      VaultGalleryTab(
        shots: _savedShots,
        onDeleteShot: _deleteShotFromVault,
      ),
      StudioImportTab(onShotProcessed: _addShotToVault),
      const SettingsAndProTab(),
    ];

    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      body: IndexedStack(
        index: _currentTabIndex,
        children: screens,
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentTabIndex,
        onTap: (idx) => setState(() => _currentTabIndex = idx),
        type: BottomNavigationBarType.fixed,
        backgroundColor: const Color(0xFF1E1E1E),
        selectedItemColor: const Color(0xFFFFD700),
        unselectedItemColor: Colors.white54,
        selectedFontSize: 11,
        unselectedFontSize: 11,
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.camera_alt_rounded),
            label: 'Pitik Cam',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.photo_library_rounded),
            label: 'Vault',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.auto_fix_high_rounded),
            label: 'AI Studio',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.settings_rounded),
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// TAB 1: LIVE VINTAGE & AI AUTO-SMILE CAMERA
// ============================================================================
class SmartVintageCameraTab extends StatefulWidget {
  final List<CameraDescription> cameras;
  final Function(VintageShot) onShotCaptured;
  final int totalVaultCount;

  const SmartVintageCameraTab({
    super.key,
    required this.cameras,
    required this.onShotCaptured,
    required this.totalVaultCount,
  });

  @override
  State<SmartVintageCameraTab> createState() => _SmartVintageCameraTabState();
}

class _SmartVintageCameraTabState extends State<SmartVintageCameraTab> {
  CameraController? _controller;
  late FaceDetector _faceDetector;
  int _selectedCameraIndex = 0;

  bool _isRecording = false;
  bool _isProcessingFrame = false;
  bool _showGrid = true;
  bool _isMirrored = true;
  bool _portraitBokehOn = false;
  bool _beautySmoothOn = true;
  bool _cinemaBarsOn = false;
  bool _prismGlowOn = false;

  // Step 1: Self-Timer & Exposure Brightness Controls
  int _timerSeconds = 0; // 0 = Off, 3 = 3s, 10 = 10s
  int _countdownRemaining = 0;
  double _exposureOffset = 0.0;
  double _minExposure = -2.0;
  double _maxExposure = 2.0;

  FlashMode _flashMode = FlashMode.off;
  double _minZoom = 1.0;
  double _maxZoom = 1.0;
  double _currentZoom = 1.0;
  double _baseZoom = 1.0;
  Offset? _focusPoint;

  bool _dateStampEnabled = true;
  Timer? _aiFallbackTimer;
  bool _isTakingAutoSnap = false;
  DateTime _lastAutoCapture =
      DateTime.now().subtract(const Duration(seconds: 5));
  int _autoCapturedCount = 0;
  String _aiStatusHint = "Clean Vivid Pro • Ready";

  String? _cameraError;
  int _selectedFilterIdx = 0;

  final List<Map<String, dynamic>> _filmPresets = [
    // --- MODERN CAMERA EFFECTS ---
    {
      'name': 'Clean Vivid Pro',
      'matrix': [
        1.14,
        -0.04,
        -0.02,
        0,
        6,
        -0.03,
        1.14,
        -0.03,
        0,
        6,
        -0.02,
        -0.04,
        1.16,
        0,
        8,
        0.00,
        0.00,
        0.00,
        1,
        0,
      ],
    },
    {
      'name': 'Soft Korean Glow',
      'matrix': [
        1.06,
        0.05,
        0.03,
        0,
        14,
        0.03,
        1.05,
        0.03,
        0,
        13,
        0.02,
        0.04,
        1.07,
        0,
        15,
        0.00,
        0.00,
        0.00,
        1,
        0,
      ],
    },
    {
      'name': 'Golden Hour',
      'matrix': [
        1.22,
        0.08,
        -0.02,
        0,
        12,
        0.04,
        1.08,
        0.00,
        0,
        6,
        -0.04,
        0.02,
        0.86,
        0,
        2,
        0.00,
        0.00,
        0.00,
        1,
        0,
      ],
    },
    {
      'name': 'Teal & Orange',
      'matrix': [
        1.24,
        0.06,
        -0.08,
        0,
        6,
        0.00,
        1.04,
        0.06,
        0,
        4,
        -0.08,
        0.10,
        1.18,
        0,
        10,
        0.00,
        0.00,
        0.00,
        1,
        0,
      ],
    },
    {
      'name': 'Matte Moody',
      'matrix': [
        0.96,
        0.02,
        0.02,
        0,
        12,
        0.02,
        0.96,
        0.03,
        0,
        12,
        0.03,
        0.04,
        1.02,
        0,
        16,
        0.00,
        0.00,
        0.00,
        1,
        0,
      ],
    },
    // --- CLASSIC VINTAGE PRESETS ---
    {
      'name': 'Kodak Gold 400',
      'matrix': [
        1.12,
        0.08,
        0.02,
        0,
        10,
        0.04,
        1.05,
        0.02,
        0,
        5,
        0.00,
        0.04,
        0.85,
        0,
        12,
        0.00,
        0.00,
        0.00,
        1,
        0,
      ],
    },
    {
      'name': 'Fuji Superia',
      'matrix': [
        0.95,
        0.05,
        0.02,
        0,
        4,
        0.02,
        1.12,
        0.05,
        0,
        8,
        0.03,
        0.06,
        1.05,
        0,
        10,
        0.00,
        0.00,
        0.00,
        1,
        0,
      ],
    },
    {
      'name': '90s Warm Sepia',
      'matrix': [
        1.20,
        0.18,
        0.08,
        0,
        15,
        0.10,
        1.02,
        0.05,
        0,
        8,
        0.02,
        0.05,
        0.72,
        0,
        5,
        0.00,
        0.00,
        0.00,
        1,
        0,
      ],
    },
    {
      'name': 'Noir B&W 1960',
      'matrix': [
        0.33,
        0.59,
        0.11,
        0,
        5,
        0.33,
        0.59,
        0.11,
        0,
        5,
        0.33,
        0.59,
        0.11,
        0,
        5,
        0.00,
        0.00,
        0.00,
        1,
        0,
      ],
    },
  ];

  @override
  void initState() {
    super.initState();
    _initCamera(_selectedCameraIndex);
    _faceDetector = FaceDetector(
      options: FaceDetectorOptions(
        enableClassification: true,
        performanceMode: FaceDetectorMode.accurate,
        minFaceSize: 0.03, // Para ma-detect ang mukha kahit malayo / full-body
      ),
    );
  }

  Widget _buildCamFxChip({
    required String label,
    required IconData icon,
    required bool active,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: active ? Colors.amber : Colors.white10,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: active ? Colors.amber : Colors.white24,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 15,
              color: active ? Colors.black : Colors.white70,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                color: active ? Colors.black : Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _cycleFlashMode() async {
    if (_controller == null || !_controller!.value.isInitialized) return;
    if (_controller!.description.lensDirection == CameraLensDirection.front) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Walang flash sa front camera.'),
          duration: Duration(seconds: 1),
        ),
      );
      return;
    }

    FlashMode nextMode;
    switch (_flashMode) {
      case FlashMode.off:
        nextMode = FlashMode.auto;
        break;
      case FlashMode.auto:
        nextMode = FlashMode.always;
        break;
      case FlashMode.always:
        nextMode = FlashMode.torch;
        break;
      case FlashMode.torch:
        nextMode = FlashMode.off;
        break;
    }

    try {
      await _controller!.setFlashMode(nextMode);
      setState(() => _flashMode = nextMode);
      HapticFeedback.selectionClick();
    } catch (e) {
      debugPrint('Flash mode error: $e');
    }
  }

  Future<void> _handleTapToFocus(
      TapUpDetails details, BoxConstraints constraints) async {
    if (_controller == null || !_controller!.value.isInitialized) return;

    final Offset localPos = details.localPosition;
    final Offset normalizedPoint = Offset(
      (localPos.dx / constraints.maxWidth).clamp(0.0, 1.0),
      (localPos.dy / constraints.maxHeight).clamp(0.0, 1.0),
    );

    setState(() => _focusPoint = localPos);
    HapticFeedback.selectionClick();

    try {
      await _controller!.setFocusPoint(normalizedPoint);
      await _controller!.setExposurePoint(normalizedPoint);
    } catch (e) {
      debugPrint('Focus/Exposure error: $e');
    }

    Future.delayed(const Duration(milliseconds: 1100), () {
      if (mounted && _focusPoint == localPos) {
        setState(() => _focusPoint = null);
      }
    });
  }

  Future<void> _handleScaleUpdate(ScaleUpdateDetails details) async {
    if (_controller == null ||
        !_controller!.value.isInitialized ||
        _maxZoom <= _minZoom) {
      return;
    }

    final double targetZoom =
        (_baseZoom * details.scale).clamp(_minZoom, _maxZoom);
    if ((targetZoom - _currentZoom).abs() > 0.02) {
      setState(() => _currentZoom = targetZoom);
      try {
        await _controller!.setZoomLevel(targetZoom);
      } catch (e) {
        debugPrint('Zoom error: $e');
      }
    }
  }

  IconData _getFlashIcon() {
    switch (_flashMode) {
      case FlashMode.off:
        return Icons.flash_off_rounded;
      case FlashMode.auto:
        return Icons.flash_auto_rounded;
      case FlashMode.always:
        return Icons.flash_on_rounded;
      case FlashMode.torch:
        return Icons.highlight_rounded;
    }
  }

  Future<void> _initCamera(int index) async {
    setState(() => _cameraError = null);

    try {
      List<CameraDescription> activeCameras = widget.cameras;
      if (activeCameras.isEmpty) {
        activeCameras = await availableCameras();
      }
      if (activeCameras.isEmpty) {
        if (mounted) {
          setState(
              () => _cameraError = "Walang nakitang webcam/camera sa device.");
        }
        return;
      }

      final prev = _controller;
      await prev?.dispose();

      final next = CameraController(
        activeCameras[index % activeCameras.length],
        ResolutionPreset.high,
        enableAudio: true,
        imageFormatGroup: kIsWeb
            ? null
            : (Platform.isAndroid
                ? ImageFormatGroup.yuv420
                : ImageFormatGroup.bgra8888),
      );

      await next.initialize();

      // Safe defaults para sa PC Webcam (walang flash/zoom/exposure sa Web)
      double minZ = 1.0;
      double maxZ = 1.0;
      double minExp = -2.0;
      double maxExp = 2.0;

      if (!kIsWeb) {
        try {
          await next.setFlashMode(FlashMode.off);
        } catch (_) {}
        try {
          minZ = await next.getMinZoomLevel();
          maxZ = await next.getMaxZoomLevel();
        } catch (_) {}
        try {
          minExp = await next.getMinExposureOffset();
          maxExp = await next.getMaxExposureOffset();
        } catch (_) {}
      }

      if (!mounted) return;
      setState(() {
        _flashMode = FlashMode.off;
        _minZoom = minZ;
        _maxZoom = maxZ.clamp(1.0, 8.0);
        _currentZoom = minZ;
        _minExposure = minExp;
        _maxExposure = maxExp > minExp ? maxExp : minExp + 4.0;
        _exposureOffset = 0.0;
        _controller = next;
        _cameraError = null;
      });
    } catch (e) {
      debugPrint("Camera init error: $e");
      if (mounted) {
        setState(() {
          _cameraError =
              "Hindi mabuksan ang webcam. I-allow ang Camera sa browser settings.\n($e)";
        });
      }
    }
  }

  Future _flipCamera() async {
    if (_isRecording || _countdownRemaining > 0 || widget.cameras.length < 2) {
      return;
    }
    _selectedCameraIndex = (_selectedCameraIndex + 1) % widget.cameras.length;
    await _initCamera(_selectedCameraIndex);
  }

  Future _takeManualVintagePhoto() async {
    if (_controller == null ||
        !_controller!.value.isInitialized ||
        _isRecording ||
        _countdownRemaining > 0) {
      return;
    }
// Self-Timer Countdown (3s / 10s)
    if (_timerSeconds > 0) {
      for (int i = _timerSeconds; i > 0; i--) {
        if (!mounted) return;
        setState(() => _countdownRemaining = i);
        HapticFeedback.selectionClick();
        await Future.delayed(const Duration(seconds: 1));
      }
      if (mounted) setState(() => _countdownRemaining = 0);
    }
    try {
      HapticFeedback.lightImpact();
      final XFile raw = await _controller!.takePicture();
      final bytes = await raw.readAsBytes(); // Gumagana sa Web at Mobile!
      img.Image? decoded = img.decodeImage(bytes);

      if (decoded == null) return;
      await _processAndSaveVintageImage(decoded, isAiAuto: false);
    } catch (e) {
      debugPrint("Manual capture error: $e");
    }
  }

  Future<void> _toggleSmartVideoSession() async {
    if (_controller == null || !_controller!.value.isInitialized) return;

    if (_isRecording) {
      _aiFallbackTimer?.cancel();
      setState(() {
        _isRecording = false;
        _aiStatusHint = "Saving AI Session...";
      });

      try {
        if (!kIsWeb && _controller!.value.isStreamingImages) {
          await _controller!.stopImageStream();
        }
      } catch (_) {}

      try {
        final videoFile = await _controller!.stopVideoRecording();
        if (!kIsWeb) {
          await GallerySaver.saveVideo(videoFile.path, albumName: 'Pitik Ko');

          // ETO ANG MAGSE-SAVE NG VIDEO SA PRIVATE VAULT:
          final dir = await getApplicationDocumentsDirectory();
          final String vaultVideoPath =
              '${dir.path}/pitik_vid_${DateTime.now().millisecondsSinceEpoch}.mp4';
          await File(videoFile.path).copy(vaultVideoPath);
          widget.onShotCaptured(
            VintageShot(
              id: DateTime.now().millisecondsSinceEpoch.toString(),
              filePath: vaultVideoPath,
              filterName: 'AI Director Video',
              capturedAt: DateTime.now(),
              isAiAutoShot: true,
            ),
          );
        }
        if (!mounted) return;
        setState(() {
          _aiStatusHint = "Saved Video + $_autoCapturedCount AI Shots!";
        });
      } catch (e) {
        debugPrint("Stop video error: $e");
        if (!mounted) return;
        setState(() {
          _aiStatusHint = "AI Cam Stopped ($_autoCapturedCount AI Shots)";
        });
      }
    } else {
      bool videoStarted = false;
      try {
        await _controller!.startVideoRecording();
        videoStarted = true;
      } catch (e) {
        debugPrint("Video record fallback (photo-only AI mode): $e");
      }

      setState(() {
        _isRecording = true;
        _autoCapturedCount = 0;
        _aiStatusHint = videoStarted
            ? "REC • AI Director Active (Ngiti na!)"
            : "AI Auto-Capture Active (Every 4s)";
      });

      bool streamStarted = false;
      if (!kIsWeb) {
        try {
          await _controller!.startImageStream((CameraImage image) {
            if (!_isProcessingFrame && _isRecording) {
              _analyzeFrameForProAngle(image);
            }
          });
          streamStarted = true;
        } catch (e) {
          debugPrint("ImageStream unsupported while recording: $e");
        }
      }

      // Fallback Auto-Shot Timer: Kung naka-PC/Web o hindi supported ang sabay na video + stream
      if (kIsWeb || !streamStarted) {
        _aiFallbackTimer?.cancel();
        _aiFallbackTimer =
            Timer.periodic(const Duration(seconds: 4), (timer) async {
          if (!_isRecording || !mounted) {
            timer.cancel();
            return;
          }
          await _captureSafeAiSnapshot();
        });
      }
    }
  }

  Future<void> _captureSafeAiSnapshot() async {
    if (_isTakingAutoSnap ||
        _controller == null ||
        !_controller!.value.isInitialized) {
      return;
    }
    _isTakingAutoSnap = true;
    try {
      if (kIsWeb || !_controller!.value.isRecordingVideo) {
        final XFile raw = await _controller!.takePicture();
        final bytes = await raw.readAsBytes();
        final img.Image? decoded = img.decodeImage(bytes);
        if (decoded != null) {
          await _processAndSaveVintageImage(decoded, isAiAuto: true);
        }
      }
    } catch (e) {
      debugPrint("Safe AI snapshot error: $e");
    } finally {
      _isTakingAutoSnap = false;
    }
  }

  Future<void> _analyzeFrameForProAngle(CameraImage image) async {
    _isProcessingFrame = true;
    try {
      final inputImage = _convertCameraImage(image);
      if (inputImage == null) return;

      final faces = await _faceDetector.processImage(inputImage);
      if (!mounted || !_isRecording) return;

      if (faces.isEmpty) {
        setState(() {
          _aiStatusHint = "AI Cam • Itapat ang mukha sa camera...";
        });
        return;
      }
      // Hanapin ang pinakamalaking ngiti sa lahat ng nakitang mukha (kahit malayo o group shot)
      double bestSmile = 0.0;
      double bestAngleY = 90.0;
      for (final f in faces) {
        final double s = f.smilingProbability ?? 0.0;
        if (s >= bestSmile) {
          bestSmile = s;
          bestAngleY = (f.headEulerAngleY ?? 0.0).abs();
        }
      }

      // 0.38 threshold para madaling ma-trigger kahit malayo ang mukha
      if (bestSmile > 0.38 && bestAngleY < 35) {
        final now = DateTime.now();
        if (now.difference(_lastAutoCapture).inSeconds >= 3) {
          _lastAutoCapture = now;
          _autoCapturedCount++;

          if (mounted) {
            setState(() {
              _aiStatusHint =
                  "Smile Detected! (${(bestSmile * 100).round()}%) • Shot #$_autoCapturedCount";
            });
          }

          final img.Image? frameImg = _convertYUV420ToImage(image);
          if (frameImg != null) {
            final int rot = _controller?.description.sensorOrientation ?? 0;
            final img.Image oriented =
                rot != 0 ? img.copyRotate(frameImg, angle: rot) : frameImg;
            await _processAndSaveVintageImage(oriented, isAiAuto: true);
          }
        }
      } else {
        if (mounted) {
          setState(() {
            _aiStatusHint =
                "Ngiti pa! (${(bestSmile * 100).round()}% / 38% needed)";
          });
        }
      }
    } catch (e) {
      debugPrint("AI smile analyze error: $e");
    } finally {
      _isProcessingFrame = false;
    }
  }

  Future<void> _processAndSaveVintageImage(img.Image image,
      {required bool isAiAuto}) async {
    // 1. I-apply muna ang Mirror flip bago ang date stamp para hindi bumaligtad ang text
    if (_isMirrored) {
      image = img.flipHorizontal(image);
    }

    final String filterName =
        _filmPresets[_selectedFilterIdx]['name'] as String;
    image = applyCleanVintageFilter(
      image,
      filterName,
      portraitBokeh: _portraitBokehOn,
      beautySmooth: _beautySmoothOn,
      prismGlow: _prismGlowOn,
      cinemaBars: _cinemaBarsOn,
    );

    if (_dateStampEnabled) {
      final stamp = DateFormat("'yy MM dd").format(DateTime.now());
      final int stampY = _cinemaBarsOn
          ? image.height - (image.height * 0.11).round() - 36
          : image.height - 50;
      img.drawString(
        image,
        stamp,
        font: img.arial24,
        x: image.width - 170,
        y: stampY,
        color: img.ColorRgb8(255, 140, 0),
      );
    }

    final Uint8List encodedJpg =
        Uint8List.fromList(img.encodeJpg(image, quality: 92));
    final String id = DateTime.now().millisecondsSinceEpoch.toString();
    String outPath = '';

    if (kIsWeb) {
      outPath = 'data:image/jpeg;base64,${base64Encode(encodedJpg)}';
    } else {
      final dir = await getApplicationDocumentsDirectory();
      outPath = '${dir.path}/pitik_$id.jpg';
      await File(outPath).writeAsBytes(encodedJpg);
      await GallerySaver.saveImage(outPath, albumName: 'Pitik Ko');
    }

    widget.onShotCaptured(
      VintageShot(
        id: id,
        filePath: outPath,
        filterName: filterName,
        capturedAt: DateTime.now(),
        isAiAutoShot: isAiAuto,
      ),
    );

    if (mounted) {
      HapticFeedback.mediumImpact();
      setState(() {
        if (isAiAuto) {
          _aiStatusHint = "PITIK! ($_autoCapturedCount AI Shots Saved)";
        } else {
          _aiStatusHint = "Saved to Vault & Gallery!";
        }
      });
    }
  }

  InputImage? _convertCameraImage(CameraImage image) {
    if (_controller == null) return null;
    final camera = widget.cameras[_selectedCameraIndex];
    final rotation =
        InputImageRotationValue.fromRawValue(camera.sensorOrientation);
    if (rotation == null) return null;
    final format = InputImageFormatValue.fromRawValue(image.format.raw);
    if (format == null ||
        (Platform.isAndroid &&
            format != InputImageFormat.nv21 &&
            format != InputImageFormat.yuv420) ||
        (Platform.isIOS && format != InputImageFormat.bgra8888)) {
      return null;
    }

    if (image.planes.isEmpty) return null;
    final plane = image.planes.first;
    return InputImage.fromBytes(
      bytes: plane.bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: format,
        bytesPerRow: plane.bytesPerRow,
      ),
    );
  }

  img.Image? _convertYUV420ToImage(CameraImage image) {
    final int width = image.width;
    final int height = image.height;
    final img.Image outImg = img.Image(width: width, height: height);
    if (Platform.isIOS) {
      final plane = image.planes[0];
      return img.Image.fromBytes(
        width: width,
        height: height,
        bytes: plane.bytes.buffer,
        order: img.ChannelOrder.bgra,
      );
    }
    final Uint8List yuvBytes = image.planes[0].bytes;
    final int frameSize = width * height;
    for (int j = 0, yp = 0; j < height; j++) {
      int uvp = frameSize + (j >> 1) * width;
      int u = 0, v = 0;
      for (int i = 0; i < width; i++, yp++) {
        int y = (0xff & yuvBytes[yp]) - 16;
        if (y < 0) y = 0;
        if ((i & 1) == 0 && uvp + 1 < yuvBytes.length) {
          v = (0xff & yuvBytes[uvp++]) - 128;
          u = (0xff & yuvBytes[uvp++]) - 128;
        }
        int y1192 = 1192 * y;
        int r = (y1192 + 1634 * v).clamp(0, 262143) >> 10;
        int g = (y1192 - 833 * v - 400 * u).clamp(0, 262143) >> 10;
        int b = (y1192 + 2066 * u).clamp(0, 262143) >> 10;
        outImg.setPixelRgb(i, j, r, g, b);
      }
    }
    return outImg;
  }

  @override
  void dispose() {
    _aiFallbackTimer?.cancel();
    _controller?.dispose();
    _faceDetector.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_cameraError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.videocam_off_rounded,
                  color: Color(0xFFFFD700), size: 64),
              const SizedBox(height: 16),
              Text(
                _cameraError!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                onPressed: () => _initCamera(_selectedCameraIndex),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFFFD700),
                  foregroundColor: Colors.black,
                ),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text("SUBUKAN ULIT / ALLOW CAMERA",
                    style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ),
      );
    }

    if (_controller == null || !_controller!.value.isInitialized) {
      return const Center(
        child: CircularProgressIndicator(color: Color(0xFFFFD700)),
      );
    }

    return SafeArea(
      child: Column(
        children: [
          // ===================================================================
          // 1. TOP BAR (Status Pill + Flash, Grid, at Date Stamp)
          // ===================================================================
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1A1A1A),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: _isRecording
                            ? Colors.redAccent
                            : const Color(0xFFFFD700).withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_isRecording)
                          const Padding(
                            padding: EdgeInsets.only(right: 6),
                            child: Icon(Icons.fiber_manual_record,
                                color: Colors.redAccent, size: 12),
                          ),
                        Flexible(
                          child: Text(
                            _aiStatusHint,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFFFFD700),
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                if (!kIsWeb)
                  _topIconBtn(
                    icon: _getFlashIcon(),
                    isActive: _flashMode != FlashMode.off,
                    onTap: _cycleFlashMode,
                  ),
                _topIconBtn(
                  icon: Icons.flip_rounded,
                  isActive: _isMirrored,
                  onTap: () => setState(() => _isMirrored = !_isMirrored),
                ),
                _topIconBtn(
                  icon: _showGrid
                      ? Icons.grid_on_rounded
                      : Icons.grid_off_rounded,
                  isActive: _showGrid,
                  onTap: () => setState(() => _showGrid = !_showGrid),
                ),
                _topIconBtn(
                  icon: Icons.date_range_rounded,
                  isActive: _dateStampEnabled,
                  onTap: () =>
                      setState(() => _dateStampEnabled = !_dateStampEnabled),
                ),
              ],
            ),
          ),

          // ===================================================================
          // 2. CLEAN CAMERA VIEWFINDER (Walang nakaharang na buttons sa mukha)
          // ===================================================================
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (details) => _handleTapToFocus(details, constraints),
                  onScaleStart: (_) => _baseZoom = _currentZoom,
                  onScaleUpdate: _handleScaleUpdate,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Container(
                          color: Colors.black,
                          alignment: Alignment.center,
                          child: AspectRatio(
                            aspectRatio: kIsWeb
                                ? _controller!.value.aspectRatio
                                : (1 / _controller!.value.aspectRatio),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                Transform.flip(
                                  flipX: _isMirrored,
                                  child: CameraPreview(_controller!),
                                ),
                                IgnorePointer(
                                  child: Container(
                                    color: _getSafePreviewTint(
                                      _filmPresets[_selectedFilterIdx]['name']
                                          as String,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (_portraitBokehOn)
                          IgnorePointer(
                            child: Container(
                              decoration: BoxDecoration(
                                gradient: RadialGradient(
                                  center: Alignment.center,
                                  radius: 0.72,
                                  colors: [
                                    Colors.transparent,
                                    Colors.black.withValues(alpha: 0.35),
                                  ],
                                  stops: const [0.55, 1.0],
                                ),
                              ),
                            ),
                          ),
                        if (_prismGlowOn)
                          IgnorePointer(
                            child: Container(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [
                                    Colors.amber.withValues(alpha: 0.22),
                                    Colors.pinkAccent.withValues(alpha: 0.12),
                                    Colors.transparent,
                                  ],
                                  stops: const [0.0, 0.35, 0.85],
                                ),
                              ),
                            ),
                          ),
                        if (_cinemaBarsOn) ...[
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            height: 36,
                            child: IgnorePointer(
                                child: Container(color: Colors.black)),
                          ),
                          Positioned(
                            bottom: 0,
                            left: 0,
                            right: 0,
                            height: 36,
                            child: IgnorePointer(
                                child: Container(color: Colors.black)),
                          ),
                        ],
                        if (_showGrid)
                          IgnorePointer(
                            child: CustomPaint(painter: _RuleOfThirdsPainter()),
                          ),
                        if (_focusPoint != null)
                          Positioned(
                            left: _focusPoint!.dx - 32,
                            top: _focusPoint!.dy - 32,
                            child: Container(
                              width: 64,
                              height: 64,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                    color: const Color(0xFFFFD700), width: 2),
                              ),
                            ),
                          ),
                        if (_currentZoom > _minZoom + 0.05)
                          Positioned(
                            top: 12,
                            left: 12,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.black87,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                    color: const Color(0xFFFFD700), width: 1),
                              ),
                              child: Text(
                                '${_currentZoom.toStringAsFixed(1)}x',
                                style: const TextStyle(
                                  color: Color(0xFFFFD700),
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        if (!kIsWeb)
                          Positioned(
                            right: 8,
                            top: 32,
                            bottom: 32,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(Icons.wb_sunny_rounded,
                                    color: Color(0xFFFFD700), size: 15),
                                Expanded(
                                  child: RotatedBox(
                                    quarterTurns: 3,
                                    child: SliderTheme(
                                      data: SliderTheme.of(context).copyWith(
                                        trackHeight: 2,
                                        thumbShape: const RoundSliderThumbShape(
                                            enabledThumbRadius: 6),
                                      ),
                                      child: Slider(
                                        value: _exposureOffset.clamp(
                                            _minExposure, _maxExposure),
                                        min: _minExposure,
                                        max: _maxExposure,
                                        activeColor: const Color(0xFFFFD700),
                                        inactiveColor: Colors.white24,
                                        onChanged: (val) async {
                                          setState(() => _exposureOffset = val);
                                          try {
                                            await _controller
                                                ?.setExposureOffset(val);
                                          } catch (_) {}
                                        },
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (_countdownRemaining > 0)
                          Center(
                            child: Container(
                              width: 100,
                              height: 100,
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.65),
                                shape: BoxShape.circle,
                                border: Border.all(
                                    color: const Color(0xFFFFD700), width: 3),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                '$_countdownRemaining',
                                style: const TextStyle(
                                  color: Color(0xFFFFD700),
                                  fontSize: 50,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
// ===================================================================
// 3. COMPACT BOTTOM DOCK (1 Combined Strip + Shutter Bar)
// ===================================================================
          Container(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
            color: Colors.black,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: 32,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
// Film Presets
                      ...List.generate(_filmPresets.length, (i) {
                        final selected = i == _selectedFilterIdx;
                        final name = _filmPresets[i]['name'] as String;
                        return GestureDetector(
                          onTap: () {
                            setState(() {
                              _selectedFilterIdx = i;
                              _aiStatusHint = "$name • Ready";
                            });
                          },
                          child: Container(
                            margin: const EdgeInsets.only(right: 6),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(
                              color: selected
                                  ? const Color(0xFFFFD700)
                                  : const Color(0xFF1E1E1E),
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Center(
                              child: Text(
                                name,
                                style: TextStyle(
                                  color:
                                      selected ? Colors.black : Colors.white70,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                      const VerticalDivider(color: Colors.white24, width: 14),
// Effects & Timer Chips
                      _buildCamFxChip(
                        label:
                            _timerSeconds == 0 ? 'Timer' : '${_timerSeconds}s',
                        icon: Icons.timer_outlined,
                        active: _timerSeconds > 0,
                        onTap: () {
                          setState(() {
                            _timerSeconds = _timerSeconds == 0
                                ? 3
                                : (_timerSeconds == 3 ? 10 : 0);
                          });
                        },
                      ),
                      const SizedBox(width: 6),
                      _buildCamFxChip(
                        label: 'Beauty',
                        icon: Icons.face_retouching_natural,
                        active: _beautySmoothOn,
                        onTap: () =>
                            setState(() => _beautySmoothOn = !_beautySmoothOn),
                      ),
                      const SizedBox(width: 6),
                      _buildCamFxChip(
                        label: 'Bokeh',
                        icon: Icons.blur_on_rounded,
                        active: _portraitBokehOn,
                        onTap: () => setState(
                            () => _portraitBokehOn = !_portraitBokehOn),
                      ),
                      const SizedBox(width: 6),
                      _buildCamFxChip(
                        label: 'Prism',
                        icon: Icons.flare_rounded,
                        active: _prismGlowOn,
                        onTap: () =>
                            setState(() => _prismGlowOn = !_prismGlowOn),
                      ),
                      const SizedBox(width: 6),
                      _buildCamFxChip(
                        label: 'Cinema',
                        icon: Icons.movie_filter_outlined,
                        active: _cinemaBarsOn,
                        onTap: () =>
                            setState(() => _cinemaBarsOn = !_cinemaBarsOn),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    IconButton(
                      onPressed: _isRecording ? null : _flipCamera,
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0xFF1E1E1E),
                        padding: const EdgeInsets.all(12),
                      ),
                      icon: const Icon(Icons.flip_camera_ios_rounded,
                          color: Colors.white, size: 22),
                    ),
                    GestureDetector(
                      onTap: _takeManualVintagePhoto,
                      child: Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                              color: const Color(0xFFFFD700), width: 4),
                          color: Colors.white,
                        ),
                        child: const Icon(Icons.camera_alt_rounded,
                            color: Colors.black, size: 28),
                      ),
                    ),
                    GestureDetector(
                      onTap: _toggleSmartVideoSession,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: _isRecording
                              ? Colors.redAccent
                              : const Color(0xFF1E1E1E),
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(
                            color: _isRecording
                                ? Colors.white
                                : const Color(0xFFFFD700),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _isRecording ? Icons.stop : Icons.auto_awesome,
                              color: _isRecording
                                  ? Colors.white
                                  : const Color(0xFFFFD700),
                              size: 18,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              _isRecording ? 'STOP' : 'AI CAM',
                              style: TextStyle(
                                color: _isRecording
                                    ? Colors.white
                                    : const Color(0xFFFFD700),
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _topIconBtn({
    required IconData icon,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            color: isActive ? const Color(0xFFFFD700) : const Color(0xFF1E1E1E),
            shape: BoxShape.circle,
          ),
          child: Icon(
            icon,
            size: 16,
            color: isActive ? Colors.black : Colors.white70,
          ),
        ),
      ),
    );
  }
}

Color _getSafePreviewTint(String filterName) {
  switch (filterName) {
    case 'Soft Korean Glow':
      return const Color(0xFFFFE4E1).withValues(alpha: 0.12);
    case 'Golden Hour':
      return const Color(0xFFFFA500).withValues(alpha: 0.16);
    case 'Teal & Orange':
      return const Color(0xFF008080).withValues(alpha: 0.12);
    case 'Matte Moody':
      return const Color(0xFF2C3E50).withValues(alpha: 0.18);
    case 'Kodak Gold 400':
      return const Color(0xFFFFD700).withValues(alpha: 0.14);
    case 'Fuji Superia':
      return const Color(0xFF2E8B57).withValues(alpha: 0.12);
    case '90s Warm Sepia':
      return const Color(0xFF8B4513).withValues(alpha: 0.22);
    case 'Noir B&W 1960':
      return const Color(0xFF111111).withValues(alpha: 0.25);
    default:
      return Colors.transparent;
  }
}

class _RuleOfThirdsPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.22)
      ..strokeWidth = 1;
    canvas.drawLine(
        Offset(size.width / 3, 0), Offset(size.width / 3, size.height), paint);
    canvas.drawLine(Offset(2 * size.width / 3, 0),
        Offset(2 * size.width / 3, size.height), paint);
    canvas.drawLine(
        Offset(0, size.height / 3), Offset(size.width, size.height / 3), paint);
    canvas.drawLine(Offset(0, 2 * size.height / 3),
        Offset(size.width, 2 * size.height / 3), paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ============================================================================
// TAB 2: PRIVATE PHOTO VAULT GALLERY
// ============================================================================
// TAB 2: PRIVATE PHOTO VAULT GALLERY
// ============================================================================
class VaultGalleryTab extends StatelessWidget {
  final List<VintageShot> shots;
  final Function(VintageShot) onDeleteShot;

  const VaultGalleryTab({
    super.key,
    required this.shots,
    required this.onDeleteShot,
  });

  Widget _buildShotImage(String path, {BoxFit fit = BoxFit.cover}) {
    if (path.toLowerCase().endsWith('.mp4')) {
      return Container(
        color: const Color(0xFF181818),
        alignment: Alignment.center,
        child: const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.play_circle_fill_rounded,
                color: Color(0xFFFFD700), size: 48),
            SizedBox(height: 6),
            Text(
              'AI CAM VIDEO',
              style: TextStyle(
                color: Colors.white70,
                fontSize: 11,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      );
    }
    if (kIsWeb && path.startsWith('data:')) {
      final base64Str = path.split(',').last;
      return Image.memory(base64Decode(base64Str), fit: fit);
    }
    return Image.file(File(path), fit: fit);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: AppBar(
        title: Text('PRIVATE VAULT (${shots.length})',
            style: const TextStyle(
                color: Color(0xFFFFD700),
                fontWeight: FontWeight.bold,
                fontSize: 16)),
        centerTitle: true,
      ),
      body: shots.isEmpty
          ? const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.photo_library_outlined,
                      color: Colors.white24, size: 64),
                  SizedBox(height: 12),
                  Text('Wala pang pitik sa vault.',
                      style: TextStyle(color: Colors.white54)),
                ],
              ),
            )
          : GridView.builder(
              padding: const EdgeInsets.all(12),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 0.78,
              ),
              itemCount: shots.length,
              itemBuilder: (context, idx) {
                final shot = shots[idx];
                return GestureDetector(
                  onTap: () {
                    final TransformationController viewerCtrl =
                        TransformationController();
                    showDialog(
                      context: context,
                      useSafeArea: false,
                      builder: (dialogCtx) => Dialog.fullscreen(
                        backgroundColor: Colors.black,
                        child: SafeArea(
                          child: Column(
                            children: [
                              // Top bar: Hint, Reset Zoom, at Close
                              Container(
                                color: const Color(0xFF141414),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 6),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        shot.filterName,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Color(0xFFFFD700),
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          tooltip: 'Reset Zoom',
                                          icon: const Icon(
                                              Icons.zoom_out_map_rounded,
                                              color: Color(0xFFFFD700),
                                              size: 22),
                                          onPressed: () {
                                            viewerCtrl.value =
                                                Matrix4.identity();
                                          },
                                        ),
                                        IconButton(
                                          tooltip: 'Close',
                                          icon: const Icon(Icons.close_rounded,
                                              color: Colors.white, size: 26),
                                          onPressed: () =>
                                              Navigator.pop(dialogCtx),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              // Full-Screen Zoomable Image Area
                              Expanded(
                                child: SizedBox.expand(
                                  child: GestureDetector(
                                    onDoubleTap: () {
                                      if (viewerCtrl.value.getMaxScaleOnAxis() >
                                          1.1) {
                                        viewerCtrl.value = Matrix4.identity();
                                      } else {
                                        viewerCtrl.value = Matrix4.identity()
                                          ..scaleByDouble(2.5, 2.5, 1.0, 1.0);
                                      }
                                    },
                                    child: InteractiveViewer(
                                      transformationController: viewerCtrl,
                                      minScale: 1.0,
                                      maxScale: 6.0,
                                      panEnabled: true,
                                      scaleEnabled: true,
                                      boundaryMargin:
                                          const EdgeInsets.all(double.infinity),
                                      child: Center(
                                        child: _buildShotImage(shot.filePath,
                                            fit: BoxFit.contain),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              // Bottom Action Bar
                              Container(
                                color: const Color(0xFF141414),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 10),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceAround,
                                  children: [
                                    if (!kIsWeb)
                                      TextButton.icon(
                                        onPressed: () {
                                          Share.shareXFiles(
                                              [XFile(shot.filePath)],
                                              text:
                                                  'Pitik Ko: ${shot.filterName}');
                                        },
                                        icon: const Icon(Icons.share,
                                            color: Color(0xFFFFD700)),
                                        label: const Text('Share',
                                            style: TextStyle(
                                                color: Color(0xFFFFD700))),
                                      ),
                                    TextButton.icon(
                                      onPressed: () {
                                        Navigator.pop(dialogCtx);
                                        _exportPolaroidFromVault(context, shot);
                                      },
                                      icon: const Icon(
                                          Icons.photo_album_outlined,
                                          color: Color(0xFFFFD700)),
                                      label: const Text('Polaroid',
                                          style: TextStyle(
                                              color: Color(0xFFFFD700),
                                              fontWeight: FontWeight.bold)),
                                    ),
                                    TextButton.icon(
                                      onPressed: () {
                                        Navigator.pop(dialogCtx);
                                        onDeleteShot(shot);
                                      },
                                      icon: const Icon(Icons.delete,
                                          color: Colors.redAccent),
                                      label: const Text('Delete',
                                          style: TextStyle(
                                              color: Colors.redAccent)),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E1E1E),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: shot.isAiAutoShot
                            ? const Color(0xFF00E676)
                            : Colors.white12,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: _buildShotImage(shot.filePath)),
                        Padding(
                          padding: const EdgeInsets.all(8),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  shot.filterName,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold),
                                ),
                              ),
                              if (shot.isAiAutoShot)
                                const Icon(Icons.auto_awesome,
                                    size: 14, color: Color(0xFF00E676)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}

Future<void> _exportPolaroidFromVault(
    BuildContext context, VintageShot shot) async {
  try {
    Uint8List rawBytes;
    if (kIsWeb && shot.filePath.startsWith('data:')) {
      rawBytes = base64Decode(shot.filePath.split(',').last);
    } else {
      rawBytes = await File(shot.filePath).readAsBytes();
    }

    final String dateStr = DateFormat('MMM dd, yyyy').format(shot.capturedAt);
    final String caption = '${shot.filterName}  •  $dateStr';

    final Uint8List polaroidJpg = await compute(
      _buildPolaroidFrameIsolate,
      {'bytes': rawBytes, 'caption': caption},
    );

    final String id = DateTime.now().millisecondsSinceEpoch.toString();
    if (kIsWeb) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Nabuo na ang Polaroid Frame!'),
          backgroundColor: Colors.green,
        ),
      );
      return;
    }

    final dir = await getApplicationDocumentsDirectory();
    final String outPath = '${dir.path}/pitik_polaroid_$id.jpg';
    await File(outPath).writeAsBytes(polaroidJpg);
    await GallerySaver.saveImage(outPath, albumName: 'Pitik Ko');

    if (!context.mounted) return;
    HapticFeedback.mediumImpact();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Na-save na ang Polaroid Frame sa Gallery!'),
        backgroundColor: Colors.green,
      ),
    );
    await Share.shareXFiles(
      [XFile(outPath)],
      text: 'Captured with Pitik Ko (${shot.filterName})',
    );
  } catch (e) {
    debugPrint('Polaroid export error: $e');
  }
}

// ============================================================================
// TAB 3: PRO AI PHOTO ENHANCER & OLD PHOTO RESTORATION STUDIO
// ============================================================================
// ============================================================================
// TAB 3: 100% OFFLINE PRO PHOTO ENHANCER & OLD PHOTO RESTORATION STUDIO
// ============================================================================
class StudioImportTab extends StatefulWidget {
  final Function(VintageShot) onShotProcessed;
  const StudioImportTab({super.key, required this.onShotProcessed});

  @override
  State<StudioImportTab> createState() => _StudioImportTabState();
}

class _StudioImportTabState extends State<StudioImportTab>
    with SingleTickerProviderStateMixin {
  late final AnimationController _scanController;
  final TransformationController _zoomController = TransformationController();
  bool _isZoomedIn = false;

  bool _isProcessing = false;
  String _renderStatusText = 'Rendering Pro HD...';

  Uint8List? _originalBytes;
  Uint8List? _preparedBaseBytes;
  Uint8List? _displayBytes;

  double _sliderPosition = 0.5;
  double _enhanceStrength = 0.85;
  bool _upscale2x = false;
  String _selectedMode = 'DSLR Studio Colorize';

  // Custom Manual Fine-Tune Controls
  bool _showFineTune = false;
  double _customBrightness = 0.0;
  double _customContrast = 0.0;
  double _customWarmth = 0.0;
  double _customSharpness = 0.0;

  final List<String> _restoreModes = [
    'DSLR Studio Colorize',
    'Auto AI Restore',
    'Face & Portrait HD',
    'Old Photo De-Fade',
    'Night & Shadow Boost',
    'HDR Studio Pop',
  ];

  @override
  void initState() {
    super.initState();
    _scanController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    );
  }

  @override
  void dispose() {
    _scanController.dispose();
    _zoomController.dispose();
    super.dispose();
  }

  void _togglePreviewZoom(double width) {
    setState(() {
      _isZoomedIn = !_isZoomedIn;
      if (_isZoomedIn) {
        final double dx = -width * 0.65;
        final double dy = -width * 0.45;
        _zoomController.value = Matrix4.identity()
          ..translateByDouble(dx, dy, 0.0, 1.0)
          ..scaleByDouble(2.3, 2.3, 1.0, 1.0);
      } else {
        _zoomController.value = Matrix4.identity();
      }
    });
    HapticFeedback.selectionClick();
  }

  Future<void> _runFreeHuggingFaceCodeFormer() async {
    if (_preparedBaseBytes == null || _isProcessing) return;

    setState(() {
      _isProcessing = true;
      _renderStatusText = 'Preparing Photo for Neural AI...';
    });
    _scanController.repeat(reverse: true);

    try {
      final prefs = await SharedPreferences.getInstance();
      final String hfToken = prefs.getString('hf_token') ?? '';

      final Uint8List colorizedBase = await compute(
        _proOfflineEnhancerIsolate,
        _EnhanceParams(
          bytes: _preparedBaseBytes!,
          mode: 'DSLR Studio Colorize',
          strength: 0.85,
          upscale2x: false,
        ),
      );

      final Map<String, String> authHeaders = {
        if (hfToken.isNotEmpty) 'Authorization': 'Bearer $hfToken',
      };

      final List<String> spaceHosts = [
        'sczhou-codeformer' '.' 'hf.space',
        'akhaliq-codeformer' '.' 'hf.space',
      ];

      String? lastErr;

      for (final host in spaceHosts) {
        try {
          final String spaceOrigin = 'https://$host';
          if (mounted) {
            setState(() => _renderStatusText = 'Waking up Neural GPU...');
          }

          // Step 0: Wake-up ping para magising ang sleeping HF Space
          await http
              .get(Uri.parse('$spaceOrigin/config'), headers: authHeaders)
              .timeout(const Duration(seconds: 12));

          if (mounted) {
            setState(() => _renderStatusText = 'Uploading to Neural AI...');
          }

          // Step A: Upload JPEG bytes
          final uploadReq = http.MultipartRequest(
            'POST',
            Uri.parse('$spaceOrigin/gradio_api/upload'),
          );
          uploadReq.headers.addAll(authHeaders);
          uploadReq.files.add(
            http.MultipartFile.fromBytes(
              'files',
              colorizedBase,
              filename: 'portrait.jpg',
            ),
          );

          final streamedUpload =
              await uploadReq.send().timeout(const Duration(seconds: 20));
          final uploadRes = await http.Response.fromStream(streamedUpload);

          if (uploadRes.statusCode != 200) {
            lastErr = 'HTTP ${uploadRes.statusCode}';
            continue;
          }

          final List<dynamic> uploadedPaths = jsonDecode(uploadRes.body);
          if (uploadedPaths.isEmpty) continue;
          final String serverFilePath = uploadedPaths.first.toString();

          if (mounted) {
            setState(() =>
                _renderStatusText = 'AI Reconstructing Face (CodeFormer)...');
          }

          // Step B: Submit prediction
          final http.Response submitRes = await http
              .post(
                Uri.parse('$spaceOrigin/gradio_api/call/predict'),
                headers: {
                  'Content-Type': 'application/json',
                  ...authHeaders,
                },
                body: jsonEncode({
                  'data': [
                    {
                      'path': serverFilePath,
                      'url': '$spaceOrigin/gradio_api/file=$serverFilePath',
                      'orig_name': 'portrait.jpg',
                      'meta': {'_type': 'gradio.FileData'},
                    },
                    true,
                    true,
                    true,
                    _upscale2x ? 2 : 1,
                    0.70,
                  ],
                }),
              )
              .timeout(const Duration(seconds: 25));

          if (submitRes.statusCode != 200) {
            lastErr = 'HTTP ${submitRes.statusCode}';
            continue;
          }

          final Map<String, dynamic> submitJson = jsonDecode(submitRes.body);
          final String? eventId = submitJson['event_id']?.toString();
          if (eventId == null || eventId.isEmpty) continue;

          // Step C: Kunin ang result
          final http.Response streamRes = await http
              .get(
                Uri.parse('$spaceOrigin/gradio_api/call/predict/$eventId'),
                headers: authHeaders,
              )
              .timeout(const Duration(seconds: 60));

          if (streamRes.statusCode == 200 &&
              !streamRes.body.contains('event: error')) {
            final RegExp urlMatch = RegExp(r'"url"\s*:\s*"([^"]+)"');
            final Match? match = urlMatch.firstMatch(streamRes.body);

            if (match != null) {
              String outImgUrl = match.group(1)!;
              if (outImgUrl.startsWith('/')) {
                outImgUrl = '$spaceOrigin$outImgUrl';
              }

              final http.Response imgRes = await http
                  .get(Uri.parse(outImgUrl), headers: authHeaders)
                  .timeout(const Duration(seconds: 25));

              if (imgRes.statusCode == 200 && mounted) {
                setState(() {
                  _displayBytes = imgRes.bodyBytes;
                  _selectedMode = 'Neural AI HD';
                  _sliderPosition = 0.5;
                  _isProcessing = false;
                });
                HapticFeedback.heavyImpact();
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Tapos na ang Neural AI Face Restoration!'),
                    backgroundColor: Colors.green,
                  ),
                );
                return;
              }
            }
          }
          lastErr = 'Queue timeout';
        } catch (innerErr) {
          lastErr = innerErr.toString();
          continue;
        }
      }

      throw Exception(lastErr ?? 'Cloud GPU busy');
    } catch (e) {
      debugPrint('Free HF CodeFormer fallback: $e');
      if (mounted) {
        final prefs = await SharedPreferences.getInstance();
        final bool hasToken = (prefs.getString('hf_token') ?? '').isNotEmpty;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              hasToken
                  ? 'Naka-sleep pa ang Cloud GPU — nag-switch sa Offline DSLR HD!'
                  : 'Maglagay ng libreng HF Token sa Settings para sa Cloud GPU (Offline HD muna ang ginamit).',
            ),
            backgroundColor: Colors.orange,
          ),
        );
        _selectedMode = 'DSLR Studio Colorize';
        await _runLocalEnhancement();
      }
    } finally {
      _scanController.stop();
      if (mounted && _isProcessing) {
        setState(() => _isProcessing = false);
      }
    }
  }

  Future<void> _resetFineTuneSliders() async {
    if (_isProcessing) return;
    setState(() {
      _customBrightness = 0.0;
      _customContrast = 0.0;
      _customWarmth = 0.0;
      _customSharpness = 0.0;
    });
    if (_originalBytes != null) {
      await _runLocalEnhancement();
    }
  }

  Future<void> _pickAndRestorePhoto() async {
    if (_isProcessing) return;
    final picker = ImagePicker();
    final XFile? picked = await picker.pickImage(source: ImageSource.gallery);
    if (picked == null) return;

    final Uint8List rawBytes = await picked.readAsBytes();

    // Ipakita AGAD ang napiling litrato para tumakbo sa ibabaw nito ang laser scan effect
    setState(() {
      _originalBytes = rawBytes;
      _displayBytes = rawBytes;
      _preparedBaseBytes = null;
      _isProcessing = true;
      _renderStatusText = 'Analyzing & Cleaning Photo...';
      _isZoomedIn = false;
      _zoomController.value = Matrix4.identity();
      _customBrightness = 0.0;
      _customContrast = 0.0;
      _customWarmth = 0.0;
      _customSharpness = 0.0;
    });
    _scanController.repeat(reverse: true);

    try {
      final Uint8List normalizedOriginal =
          await compute(_normalizeImageIsolate, rawBytes);
      final Uint8List preparedBase = await compute(
        _prepareBaseImageIsolate,
        {'bytes': normalizedOriginal, 'upscale2x': _upscale2x},
      );

      if (!mounted) return;
      setState(() {
        _originalBytes = normalizedOriginal;
        _preparedBaseBytes = preparedBase;
        _displayBytes = normalizedOriginal;
      });

      await _runLocalEnhancement();
    } catch (e) {
      debugPrint("Restoration error: $e");
      _scanController.stop();
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  Future<void> _runLocalEnhancement() async {
    if (_originalBytes == null) return;
    setState(() {
      _isProcessing = true;
      _renderStatusText = _selectedMode == 'DSLR Studio Colorize'
          ? 'Colorizing & Restoring Face...'
          : (_upscale2x
              ? '2x HD Upscaling & $_selectedMode...'
              : 'Rendering $_selectedMode...');
    });
    _scanController.repeat(reverse: true);

    try {
      final results = await Future.wait([
        compute(
          _proOfflineEnhancerIsolate,
          _EnhanceParams(
            bytes: _preparedBaseBytes ?? _originalBytes!,
            mode: _selectedMode,
            strength: _enhanceStrength,
            upscale2x: _upscale2x,
            brightness: _customBrightness,
            contrast: _customContrast,
            warmth: _customWarmth,
            sharpness: _customSharpness,
          ),
        ),
        // Minimum 1.1s para makita nang buo ang golden laser scan sweep
        Future.delayed(const Duration(milliseconds: 1100)),
      ]);

      final Uint8List enhanced = results[0] as Uint8List;

      if (mounted) {
        setState(() {
          _displayBytes = enhanced;
          _sliderPosition = 0.5;
          _isProcessing = false;
        });
        HapticFeedback.lightImpact();
      }
    } finally {
      _scanController.stop();
      if (mounted && _isProcessing) {
        setState(() => _isProcessing = false);
      }
    }
  }

  Future<void> _saveRestoredToVault() async {
    if (_displayBytes == null || _isProcessing) return;
    final String id = DateTime.now().millisecondsSinceEpoch.toString();
    String savedPathOrBase64 = '';

    if (kIsWeb) {
      savedPathOrBase64 =
          'data:image/jpeg;base64,${base64Encode(_displayBytes!)}';
    } else {
      final dir = await getApplicationDocumentsDirectory();
      savedPathOrBase64 = '${dir.path}/pitik_pro_hd_$id.jpg';
      await File(savedPathOrBase64).writeAsBytes(_displayBytes!);
      await GallerySaver.saveImage(savedPathOrBase64, albumName: 'Pitik Ko');
    }

    widget.onShotProcessed(
      VintageShot(
        id: id,
        filePath: savedPathOrBase64,
        filterName: 'Pro HD • $_selectedMode${_upscale2x ? " (2x)" : ""}',
        capturedAt: DateTime.now(),
        isAiAutoShot: true,
      ),
    );

    if (mounted) {
      HapticFeedback.mediumImpact();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Na-save na ang HD Enhanced Photo sa Vault & Gallery!'),
          backgroundColor: Colors.green,
        ),
      );
    }
  }

  Future<void> _exportBeforeAfterCollage() async {
    if (_originalBytes == null || _displayBytes == null || _isProcessing) {
      return;
    }

    setState(() {
      _isProcessing = true;
      _renderStatusText = 'Creating Before & After Collage...';
    });
    _scanController.repeat(reverse: true);

    try {
      final Uint8List collageJpg = await compute(
        _buildBeforeAfterCollageIsolate,
        [_originalBytes!, _displayBytes!],
      );

      final String id = DateTime.now().millisecondsSinceEpoch.toString();
      String outPath = '';

      if (kIsWeb) {
        outPath = 'data:image/jpeg;base64,${base64Encode(collageJpg)}';
      } else {
        final dir = await getApplicationDocumentsDirectory();
        outPath = '${dir.path}/pitik_collage_$id.jpg';
        await File(outPath).writeAsBytes(collageJpg);
        await GallerySaver.saveImage(outPath, albumName: 'Pitik Ko');
      }

      widget.onShotProcessed(
        VintageShot(
          id: id,
          filePath: outPath,
          filterName: 'Before/After • $_selectedMode',
          capturedAt: DateTime.now(),
          isAiAutoShot: true,
        ),
      );

      if (mounted) {
        HapticFeedback.mediumImpact();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
                'Na-save na ang Before & After Collage sa Vault & Gallery!'),
            backgroundColor: Colors.green,
          ),
        );
        if (!kIsWeb) {
          await Share.shareXFiles(
            [XFile(outPath)],
            text: 'Restored with Pitik Ko Pro HD ($_selectedMode)',
          );
        }
      }
    } catch (e) {
      debugPrint('Collage export error: $e');
    } finally {
      _scanController.stop();
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  Widget _buildMiniTuneSlider({
    required String label,
    required double value,
    required double min,
    required double max,
    required ValueChanged<double> onChanged,
  }) {
    return Row(
      children: [
        SizedBox(
          width: 72,
          child: Text(
            label,
            style: const TextStyle(color: Colors.white70, fontSize: 11.5),
          ),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 2.5,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
            ),
            child: Slider(
              value: value,
              min: min,
              max: max,
              activeColor: const Color(0xFFFFD700),
              inactiveColor: Colors.white24,
              onChanged: _isProcessing ? null : onChanged,
              onChangeEnd: _isProcessing ? null : (_) => _runLocalEnhancement(),
            ),
          ),
        ),
        SizedBox(
          width: 38,
          child: Text(
            value >= 0
                ? '+${value.toStringAsFixed(1)}'
                : value.toStringAsFixed(1),
            textAlign: TextAlign.right,
            style: const TextStyle(
              color: Color(0xFFFFD700),
              fontSize: 11,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool hasImage = _originalBytes != null && _displayBytes != null;

    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: AppBar(
        title: const Text('PRO HD PHOTO ENHANCER',
            style: TextStyle(
                color: Color(0xFFFFD700),
                fontWeight: FontWeight.bold,
                fontSize: 16)),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            if (_originalBytes != null) ...[
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed:
                      _isProcessing ? null : _runFreeHuggingFaceCodeFormer,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF00E676),
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: const Icon(Icons.auto_awesome, size: 19),
                  label: const Text(
                    'FREE NEURAL AI RESTORE (PHOTOREALISTIC)',
                    style:
                        TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: _restoreModes.map((mode) {
                final isSelected = mode == _selectedMode;
                return GestureDetector(
                  onTap: () async {
                    if (_isProcessing) return;
                    setState(() => _selectedMode = mode);
                    if (_originalBytes != null) {
                      await _runLocalEnhancement();
                    }
                  },
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? const Color(0xFFFFD700)
                          : const Color(0xFF1E1E1E),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: isSelected
                            ? const Color(0xFFFFD700)
                            : Colors.white24,
                      ),
                    ),
                    child: Text(
                      mode,
                      style: TextStyle(
                        color: isSelected ? Colors.black : Colors.white70,
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF1E1E1E),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                    color: const Color(0xFFFFD700).withValues(alpha: 0.3)),
              ),
              child: hasImage
                  ? Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('BEFORE (Original)',
                                style: TextStyle(
                                    color: Colors.white54, fontSize: 11)),
                            GestureDetector(
                              onTap: () => _togglePreviewZoom(
                                  MediaQuery.of(context).size.width - 64),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 3),
                                decoration: BoxDecoration(
                                  color: _isZoomedIn
                                      ? const Color(0xFFFFD700)
                                      : Colors.white10,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      _isZoomedIn
                                          ? Icons.zoom_out_rounded
                                          : Icons.zoom_in_rounded,
                                      size: 14,
                                      color: _isZoomedIn
                                          ? Colors.black
                                          : const Color(0xFFFFD700),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      _isZoomedIn ? '1.0x Reset' : '2.3x Zoom',
                                      style: TextStyle(
                                        color: _isZoomedIn
                                            ? Colors.black
                                            : const Color(0xFFFFD700),
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const Text('AFTER (Pro HD)',
                                style: TextStyle(
                                    color: Color(0xFFFFD700),
                                    fontWeight: FontWeight.bold,
                                    fontSize: 11)),
                          ],
                        ),
                        const SizedBox(height: 8),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final width = constraints.maxWidth;
                            return GestureDetector(
                              onHorizontalDragUpdate: _isZoomedIn
                                  ? null
                                  : (details) {
                                      if (_isProcessing) return;
                                      setState(() {
                                        _sliderPosition =
                                            (details.localPosition.dx / width)
                                                .clamp(0.05, 0.95);
                                      });
                                    },
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: Stack(
                                  children: [
                                    InteractiveViewer(
                                      transformationController: _zoomController,
                                      minScale: 1.0,
                                      maxScale: 4.0,
                                      panEnabled: _isZoomedIn,
                                      onInteractionEnd: (_) {
                                        final scale = _zoomController.value
                                            .getMaxScaleOnAxis();
                                        setState(
                                            () => _isZoomedIn = scale > 1.05);
                                      },
                                      child: Stack(
                                        children: [
                                          Image.memory(_displayBytes!,
                                              width: width,
                                              fit: BoxFit.contain),
                                          ClipRect(
                                            child: Align(
                                              alignment: Alignment.centerLeft,
                                              widthFactor: _sliderPosition,
                                              child: Image.memory(
                                                  _originalBytes!,
                                                  width: width,
                                                  fit: BoxFit.contain),
                                            ),
                                          ),
                                          Positioned(
                                            left: width * _sliderPosition - 1.5,
                                            top: 0,
                                            bottom: 0,
                                            child: Container(
                                              width: 3,
                                              color: const Color(0xFFFFD700),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (_isProcessing)
                                      Positioned.fill(
                                        child: AnimatedBuilder(
                                          animation: _scanController,
                                          builder: (context, _) {
                                            return Stack(
                                              children: [
                                                Container(
                                                  color: Colors.black
                                                      .withValues(alpha: 0.62),
                                                ),
                                                Align(
                                                  alignment: Alignment(
                                                    0.0,
                                                    -1.0 +
                                                        (_scanController.value *
                                                            2.0),
                                                  ),
                                                  child: Container(
                                                    height: 36,
                                                    decoration: BoxDecoration(
                                                      gradient: LinearGradient(
                                                        begin:
                                                            Alignment.topCenter,
                                                        end: Alignment
                                                            .bottomCenter,
                                                        colors: [
                                                          Colors.transparent,
                                                          const Color(
                                                                  0xFFFFD700)
                                                              .withValues(
                                                                  alpha: 0.45),
                                                          const Color(
                                                              0xFFFFD700),
                                                        ],
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                Center(
                                                  child: Column(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      const SizedBox(
                                                        width: 40,
                                                        height: 40,
                                                        child:
                                                            CircularProgressIndicator(
                                                          strokeWidth: 3.5,
                                                          valueColor:
                                                              AlwaysStoppedAnimation<
                                                                      Color>(
                                                                  Color(
                                                                      0xFFFFD700)),
                                                        ),
                                                      ),
                                                      const SizedBox(
                                                          height: 12),
                                                      Container(
                                                        padding:
                                                            const EdgeInsets
                                                                .symmetric(
                                                                horizontal: 14,
                                                                vertical: 6),
                                                        decoration:
                                                            BoxDecoration(
                                                          color: Colors.black87,
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(20),
                                                          border: Border.all(
                                                            color: const Color(
                                                                0xFFFFD700),
                                                          ),
                                                        ),
                                                        child: Text(
                                                          _renderStatusText,
                                                          style:
                                                              const TextStyle(
                                                            color: Color(
                                                                0xFFFFD700),
                                                            fontSize: 12,
                                                            fontWeight:
                                                                FontWeight.bold,
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            );
                                          },
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _isZoomedIn
                              ? 'I-drag gamit ang 1 daliri para tingnan ang detalye, o pindutin ang 1.0x Reset'
                              : 'I-slide pakaliwa o pakanan para ikumpara ang Before & After',
                          style: const TextStyle(
                              color: Colors.white38, fontSize: 11),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            const Text(
                              'Lakas:',
                              style: TextStyle(
                                  color: Colors.white70, fontSize: 12),
                            ),
                            Expanded(
                              child: Slider(
                                value: _enhanceStrength,
                                min: 0.2,
                                max: 1.0,
                                activeColor: const Color(0xFFFFD700),
                                inactiveColor: Colors.white24,
                                onChanged: _isProcessing
                                    ? null
                                    : (val) =>
                                        setState(() => _enhanceStrength = val),
                                onChangeEnd: _isProcessing
                                    ? null
                                    : (val) => _runLocalEnhancement(),
                              ),
                            ),
                            Text(
                              '${(_enhanceStrength * 100).round()}%',
                              style: const TextStyle(
                                color: Color(0xFFFFD700),
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
// Toggle para sa Custom Manual Fine-Tune Sliders
                        InkWell(
                          onTap: () =>
                              setState(() => _showFineTune = !_showFineTune),
                          borderRadius: BorderRadius.circular(10),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Row(
                                  children: [
                                    Icon(Icons.tune_rounded,
                                        color: Color(0xFFFFD700), size: 17),
                                    SizedBox(width: 6),
                                    Text(
                                      'Custom Fine-Tune (Brightness, Warmth, Sharp)',
                                      style: TextStyle(
                                          color: Color(0xFFFFD700),
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold),
                                    ),
                                  ],
                                ),
                                Icon(
                                  _showFineTune
                                      ? Icons.keyboard_arrow_up_rounded
                                      : Icons.keyboard_arrow_down_rounded,
                                  color: Colors.white70,
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (_showFineTune) ...[
                          Container(
                            padding: const EdgeInsets.all(10),
                            margin: const EdgeInsets.only(bottom: 8),
                            decoration: BoxDecoration(
                              color: Colors.black26,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.white10),
                            ),
                            child: Column(
                              children: [
                                _buildMiniTuneSlider(
                                  label: 'Brightness',
                                  value: _customBrightness,
                                  min: -35.0,
                                  max: 35.0,
                                  onChanged: (v) =>
                                      setState(() => _customBrightness = v),
                                ),
                                _buildMiniTuneSlider(
                                  label: 'Contrast',
                                  value: _customContrast,
                                  min: -0.3,
                                  max: 0.3,
                                  onChanged: (v) =>
                                      setState(() => _customContrast = v),
                                ),
                                _buildMiniTuneSlider(
                                  label: 'Warmth',
                                  value: _customWarmth,
                                  min: -25.0,
                                  max: 25.0,
                                  onChanged: (v) =>
                                      setState(() => _customWarmth = v),
                                ),
                                _buildMiniTuneSlider(
                                  label: 'Sharpness',
                                  value: _customSharpness,
                                  min: -0.3,
                                  max: 0.5,
                                  onChanged: (v) =>
                                      setState(() => _customSharpness = v),
                                ),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton.icon(
                                    onPressed: _isProcessing
                                        ? null
                                        : _resetFineTuneSliders,
                                    icon: const Icon(Icons.restart_alt,
                                        size: 16, color: Colors.white70),
                                    label: const Text('Reset Sliders',
                                        style: TextStyle(
                                            color: Colors.white70,
                                            fontSize: 11.5)),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          activeThumbColor: const Color(0xFFFFD700),
                          title: const Text(
                            '2x HD Super-Resolution Upscale',
                            style:
                                TextStyle(color: Colors.white, fontSize: 12.5),
                          ),
                          subtitle: const Text(
                            'Doblehín ang laki at linaw ng maliliit na litrato',
                            style: TextStyle(
                                color: Colors.white38, fontSize: 10.5),
                          ),
                          value: _upscale2x,
                          // ===============================================================
                          // DITO MO PALITAN ANG onChanged:
                          // ===============================================================
                          onChanged: _isProcessing
                              ? null
                              : (val) async {
                                  setState(() {
                                    _upscale2x = val;
                                    _isProcessing = true;
                                    _renderStatusText = val
                                        ? '2x HD Upscaling...'
                                        : 'Resetting 1x Resolution...';
                                  });
                                  _scanController.repeat(reverse: true);

                                  if (_originalBytes != null) {
                                    _preparedBaseBytes = await compute(
                                      _prepareBaseImageIsolate,
                                      {
                                        'bytes': _originalBytes!,
                                        'upscale2x': _upscale2x,
                                      },
                                    );
                                    await _runLocalEnhancement();
                                  }
                                },
                        ),

                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed:
                                    _isProcessing ? null : _pickAndRestorePhoto,
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.white70,
                                  side: const BorderSide(color: Colors.white24),
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 13),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(24),
                                  ),
                                ),
                                icon: const Icon(Icons.refresh, size: 17),
                                label: const Text(
                                  'Palit',
                                  maxLines: 1,
                                  softWrap: false,
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _isProcessing
                                    ? null
                                    : _exportBeforeAfterCollage,
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFFFFD700),
                                  side: const BorderSide(
                                      color: Color(0xFFFFD700)),
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 13),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(24),
                                  ),
                                ),
                                icon:
                                    const Icon(Icons.compare_rounded, size: 17),
                                label: const Text(
                                  'Collage',
                                  maxLines: 1,
                                  softWrap: false,
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 2,
                              child: ElevatedButton.icon(
                                onPressed:
                                    _isProcessing ? null : _saveRestoredToVault,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFFFFD700),
                                  foregroundColor: Colors.black,
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 13),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(24),
                                  ),
                                ),
                                icon: const Icon(Icons.check_circle_rounded,
                                    size: 17),
                                label: const Text(
                                  'SAVE HD',
                                  maxLines: 1,
                                  softWrap: false,
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    )
                  : _isProcessing
                      ? Padding(
                          padding: const EdgeInsets.symmetric(vertical: 80),
                          child: Column(
                            children: [
                              const CircularProgressIndicator(
                                  color: Color(0xFFFFD700)),
                              const SizedBox(height: 16),
                              Text(
                                _renderStatusText,
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.white70),
                              ),
                            ],
                          ),
                        )
                      : Padding(
                          padding: const EdgeInsets.symmetric(vertical: 30),
                          child: Column(
                            children: [
                              const Icon(Icons.auto_fix_high_rounded,
                                  color: Color(0xFFFFD700), size: 64),
                              const SizedBox(height: 16),
                              const Text(
                                '100% Offline Pro HD Photo Enhancer',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    fontSize: 16, fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'Walang internet, walang bayad, at unlimited. Pinapalinaw ang malabong mukha, inaayos ang kupas na kulay, at tinatanggal ang grain.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    color: Colors.white54, fontSize: 12.5),
                              ),
                              const SizedBox(height: 24),
                              ElevatedButton.icon(
                                onPressed: _pickAndRestorePhoto,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFFFFD700),
                                  foregroundColor: Colors.black,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 24, vertical: 14),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14)),
                                ),
                                icon: const Icon(
                                    Icons.add_photo_alternate_rounded),
                                label: const Text('PUMILI NG LITRATO',
                                    style:
                                        TextStyle(fontWeight: FontWeight.bold)),
                              ),
                            ],
                          ),
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
// ============================================================================
// PRO OFFLINE PIXEL ENGINE (DENOISE + AUTO-LEVELS + SHADOW LIFT + UNSHARP MASK)
// ===========================================================================

// ============================================================================
// BACKGROUND ISOLATE IMAGE ENGINE (AUTO-LEVELS + UNSHARP MASK + COLOR RESTORE)
// ============================================================================
class _EnhanceParams {
  final Uint8List bytes;
  final String mode;
  final double strength;
  final bool upscale2x;
  final double brightness; // -40 to +40
  final double contrast; // -0.3 to +0.3
  final double warmth; // -30 to +30
  final double sharpness; // -0.4 to +0.6

  _EnhanceParams({
    required this.bytes,
    required this.mode,
    required this.strength,
    required this.upscale2x,
    this.brightness = 0.0,
    this.contrast = 0.0,
    this.warmth = 0.0,
    this.sharpness = 0.0,
  });
}

Uint8List _normalizeImageIsolate(Uint8List rawBytes) {
  img.Image? decoded = img.decodeImage(rawBytes);
  if (decoded == null) return rawBytes;
  decoded = img.bakeOrientation(decoded);
  if (decoded.width > 1800 || decoded.height > 1800) {
    decoded = decoded.width >= decoded.height
        ? img.copyResize(decoded, width: 1800)
        : img.copyResize(decoded, height: 1800);
  }
  return Uint8List.fromList(img.encodeJpg(decoded, quality: 94));
}

// Step A: Isang beses lang tatakbo kapag nag-load ng pic o nag-toggle ng 2x Upscale
Uint8List _prepareBaseImageIsolate(Map<String, dynamic> args) {
  final Uint8List rawBytes = args['bytes'] as Uint8List;
  final bool upscale2x = args['upscale2x'] as bool;

  img.Image? src = img.decodeImage(rawBytes);
  if (src == null) return rawBytes;

  // 1. 2-Pass 5x5 Anti-Glitter & Paper Texture Despeckle (Isang beses lang tatakbo!)
  for (int pass = 0; pass < 2; pass++) {
    final img.Image ref = img.Image.from(src);
    final int w = src.width;
    final int h = src.height;
    final List<int> lums = List<int>.filled(25, 0);
    final List<int> rs = List<int>.filled(25, 0);
    final List<int> gs = List<int>.filled(25, 0);
    final List<int> bs = List<int>.filled(25, 0);

    for (int y = 2; y < h - 2; y++) {
      for (int x = 2; x < w - 2; x++) {
        int idx = 0;
        for (int dy = -2; dy <= 2; dy++) {
          for (int dx = -2; dx <= 2; dx++) {
            final p = ref.getPixel(x + dx, y + dy);
            final int r = p.r.toInt();
            final int g = p.g.toInt();
            final int b = p.b.toInt();
            rs[idx] = r;
            gs[idx] = g;
            bs[idx] = b;
            lums[idx] = (r * 77 + g * 150 + b * 29) >> 8;
            idx++;
          }
        }
        final int centerLum = lums[12];
        final List<int> sorted = List<int>.from(lums)..sort();
        // 36th percentile (index 9) para 100% burado ang white glitters sa buhok & suit
        final int targetLum = sorted[9];

        if ((centerLum - targetLum).abs() > 8) {
          int bestIdx = 12;
          int minDiff = 9999;
          for (int k = 0; k < 25; k++) {
            final int d = (lums[k] - targetLum).abs();
            if (d < minDiff) {
              minDiff = d;
              bestIdx = k;
            }
          }
          src.setPixelRgb(x, y, rs[bestIdx], gs[bestIdx], bs[bestIdx]);
        }
      }
    }
  }

  // 2. Edge-Preserving Paper Weave Smoothing (Bago mag-upscale)
  final img.Image smoothed = img.gaussianBlur(img.Image.from(src), radius: 3);
  final origPx = src.iterator;
  final blurPx = smoothed.iterator;
  const double edgeThreshold = 40.0;
  while (origPx.moveNext() && blurPx.moveNext()) {
    final op = origPx.current;
    final bp = blurPx.current;
    final double diff =
        ((op.r - bp.r).abs() + (op.g - bp.g).abs() + (op.b - bp.b).abs()) / 3.0;
    if (diff < edgeThreshold) {
      final double weight = 0.80 * (1.0 - (diff / edgeThreshold));
      op
        ..r = (op.r * (1 - weight) + bp.r * weight).round().clamp(0, 255)
        ..g = (op.g * (1 - weight) + bp.g * weight).round().clamp(0, 255)
        ..b = (op.b * (1 - weight) + bp.b * weight).round().clamp(0, 255);
    }
  }

  // 3. Optional 2x Super-Resolution Upscale (Malinis na ang image bago lakihan)
  if (upscale2x && src.width < 1600 && src.height < 1600) {
    src = img.copyResize(
      src,
      width: src.width * 2,
      height: src.height * 2,
      interpolation: img.Interpolation.cubic,
    );
  }

  return Uint8List.fromList(img.encodeJpg(src, quality: 94));
}

Uint8List _proOfflineEnhancerIsolate(_EnhanceParams params) {
  img.Image? src = img.decodeImage(params.bytes);
  if (src == null) return params.bytes;

  // 0. 2x Super-Resolution Upscale (kung naka-ON ang toggle)
  if (params.upscale2x) {
    final int targetW = (src.width * 2).clamp(1, 3200);
    final int targetH = (src.height * 2).clamp(1, 3200);
    src = img.copyResize(
      src,
      width: targetW,
      height: targetH,
      interpolation: img.Interpolation.cubic,
    );
  }

  final bool isColorizeMode = params.mode == 'DSLR Studio Colorize';
  final double s = params.strength.clamp(0.0, 1.0);

  // 1. Edge-Preserving Skin & Grain Denoise
  final int blurRadius =
      (isColorizeMode || params.mode == 'Old Photo De-Fade') ? 2 : 1;
  final double denoiseMix = isColorizeMode ? 0.78 : 0.60;
  const double edgeThreshold = 32.0;

  final img.Image smoothed =
      img.gaussianBlur(img.Image.from(src), radius: blurRadius);
  final origPx = src.iterator;
  final blurPx = smoothed.iterator;
  while (origPx.moveNext() && blurPx.moveNext()) {
    final op = origPx.current;
    final bp = blurPx.current;
    final double diff =
        ((op.r - bp.r).abs() + (op.g - bp.g).abs() + (op.b - bp.b).abs()) / 3.0;
    if (diff < edgeThreshold) {
      final double weight = denoiseMix * (1.0 - (diff / edgeThreshold));
      op
        ..r = (op.r * (1 - weight) + bp.r * weight).round().clamp(0, 255)
        ..g = (op.g * (1 - weight) + bp.g * weight).round().clamp(0, 255)
        ..b = (op.b * (1 - weight) + bp.b * weight).round().clamp(0, 255);
    }
  }

  // 2. Smart Auto-Levels (Luminance-locked sa Colorize para iwas weird color cast)
  final List<int> histR = List<int>.filled(256, 0);
  final List<int> histG = List<int>.filled(256, 0);
  final List<int> histB = List<int>.filled(256, 0);
  final List<int> histLum = List<int>.filled(256, 0);
  int totalPixels = 0;

  for (final p in src) {
    final int r = p.r.toInt().clamp(0, 255);
    final int g = p.g.toInt().clamp(0, 255);
    final int b = p.b.toInt().clamp(0, 255);
    histR[r]++;
    histG[g]++;
    histB[b]++;
    histLum[(0.299 * r + 0.587 * g + 0.114 * b).round().clamp(0, 255)]++;
    totalPixels++;
  }

  int findPercentile(List<int> hist, double pct) {
    final int target = (totalPixels * pct).round();
    int sum = 0;
    for (int i = 0; i < 256; i++) {
      sum += hist[i];
      if (sum >= target) return i;
    }
    return 255;
  }

  final double clipPct = isColorizeMode ? 0.015 : 0.010;
  final int minL = findPercentile(histLum, clipPct);
  final int maxL = findPercentile(histLum, 1.0 - clipPct);
  final double scaleLum = maxL > minL ? 255.0 / (maxL - minL) : 1.0;

  final int minR = isColorizeMode ? minL : findPercentile(histR, clipPct);
  final int maxR = isColorizeMode ? maxL : findPercentile(histR, 1.0 - clipPct);
  final int minG = isColorizeMode ? minL : findPercentile(histG, clipPct);
  final int maxG = isColorizeMode ? maxL : findPercentile(histG, 1.0 - clipPct);
  final int minB = isColorizeMode ? minL : findPercentile(histB, clipPct);
  final int maxB = isColorizeMode ? maxL : findPercentile(histB, 1.0 - clipPct);

  final double scaleR =
      isColorizeMode ? scaleLum : (maxR > minR ? 255.0 / (maxR - minR) : 1.0);
  final double scaleG =
      isColorizeMode ? scaleLum : (maxG > minG ? 255.0 / (maxG - minG) : 1.0);
  final double scaleB =
      isColorizeMode ? scaleLum : (maxB > minB ? 255.0 / (maxB - minB) : 1.0);

  // 3. Mode Grading + Enhanced DSLR Studio Colorize
  double satBoost = 1.18;
  double contrastBoost = 1.10;
  double shadowLift = 0.12;
  double warmthShift = 0.0;
  double sharpAmount = 0.45;

  switch (params.mode) {
    case 'DSLR Studio Colorize':
      satBoost = 1.22;
      contrastBoost = 1.16;
      shadowLift = 0.08;
      sharpAmount = 0.65;
      break;
    case 'Face & Portrait HD':
      satBoost = 1.12;
      contrastBoost = 1.08;
      shadowLift = 0.24;
      warmthShift = 6.0;
      sharpAmount = 0.55;
      break;
    case 'Old Photo De-Fade':
      satBoost = 1.15;
      contrastBoost = 1.18;
      shadowLift = -0.02;
      warmthShift = -4.0;
      sharpAmount = 0.42;
      break;
    case 'Night & Shadow Boost':
      satBoost = 1.24;
      contrastBoost = 1.07;
      shadowLift = 0.55;
      warmthShift = 2.0;
      sharpAmount = 0.40;
      break;
    case 'HDR Studio Pop':
      satBoost = 1.48;
      contrastBoost = 1.24;
      shadowLift = 0.30;
      warmthShift = 4.0;
      sharpAmount = 0.55;
      break;
  }

  for (final p in src) {
    final double origR = ((p.r - minR) * scaleR).clamp(0.0, 255.0);
    final double origG = ((p.g - minG) * scaleG).clamp(0.0, 255.0);
    final double origB = ((p.b - minB) * scaleB).clamp(0.0, 255.0);

    double r = origR;
    double g = origG;
    double b = origB;

    if (isColorizeMode) {
      final double baseLum = 0.299 * r + 0.587 * g + 0.114 * b;
      final double norm = (baseLum / 255.0).clamp(0.0, 1.0);

      final double liftedNorm = norm + shadowLift * (1.0 - norm) * (1.0 - norm);
      final double clampedNorm = liftedNorm.clamp(0.0, 1.0);
      final double sCurve = clampedNorm < 0.5
          ? 2.0 * clampedNorm * clampedNorm
          : 1.0 - 2.0 * (1.0 - clampedNorm) * (1.0 - clampedNorm);
      final double cleanLum =
          (baseLum * 0.48 + (sCurve * 255.0) * 0.52).clamp(0.0, 255.0);

      if (cleanLum < 70) {
        final double t = cleanLum / 70.0;
        r = (cleanLum * (0.93 + 0.03 * t)).clamp(0.0, 255.0);
        g = (cleanLum * (0.96 + 0.02 * t)).clamp(0.0, 255.0);
        b = (cleanLum * (1.06 - 0.03 * t)).clamp(0.0, 255.0);
      } else if (cleanLum < 105) {
        final double w = ((cleanLum - 70.0) / 35.0).clamp(0.0, 1.0);
        r = (cleanLum + 16.0 * w + 3.0).clamp(0.0, 255.0);
        g = (cleanLum + 3.0 * w).clamp(0.0, 255.0);
        b = (cleanLum - 11.0 * w).clamp(0.0, 255.0);
      } else if (cleanLum < 195) {
        final double skinBell =
            1.0 - ((cleanLum - 148.0).abs() / 48.0).clamp(0.0, 1.0);
        r = (cleanLum + 24.0 * skinBell + 5.0).clamp(0.0, 255.0);
        g = (cleanLum + 8.0 * skinBell + 1.0).clamp(0.0, 255.0);
        b = (cleanLum - 19.0 * skinBell - 3.0).clamp(0.0, 255.0);
      } else {
        final double hiWeight = ((cleanLum - 195.0) / 60.0).clamp(0.0, 1.0);
        r = (cleanLum + 5.0 * (1.0 - hiWeight)).clamp(0.0, 255.0);
        g = (cleanLum + 2.0 * (1.0 - hiWeight)).clamp(0.0, 255.0);
        b = (cleanLum - 3.0 * (1.0 - hiWeight) + 2.0 * hiWeight)
            .clamp(0.0, 255.0);
      }

      final double maxOrig = origR > origG
          ? (origR > origB ? origR : origB)
          : (origG > origB ? origG : origB);
      final double minOrig = origR < origG
          ? (origR < origB ? origR : origB)
          : (origG < origB ? origG : origB);
      final double origBlend = (maxOrig - minOrig) > 20 ? 0.30 : 0.15;

      r = (r * (1.0 - origBlend) + origR * origBlend).clamp(0.0, 255.0);
      g = (g * (1.0 - origBlend) + origG * origBlend).clamp(0.0, 255.0);
      b = (b * (1.0 - origBlend) + origB * origBlend).clamp(0.0, 255.0);

      final double cLum = 0.299 * r + 0.587 * g + 0.114 * b;
      r = (cLum + (r - cLum) * satBoost).clamp(0.0, 255.0);
      g = (cLum + (g - cLum) * satBoost).clamp(0.0, 255.0);
      b = (cLum + (b - cLum) * satBoost).clamp(0.0, 255.0);
    } else {
      final double lumNorm = (0.299 * r + 0.587 * g + 0.114 * b) / 255.0;
      final double liftFactor =
          1.0 + shadowLift * (1.0 - lumNorm) * (1.0 - lumNorm);
      r = (r * liftFactor + warmthShift).clamp(0.0, 255.0);
      g = (g * liftFactor).clamp(0.0, 255.0);
      b = (b * liftFactor - warmthShift).clamp(0.0, 255.0);

      r = ((r - 128) * contrastBoost + 128).clamp(0.0, 255.0);
      g = ((g - 128) * contrastBoost + 128).clamp(0.0, 255.0);
      b = ((b - 128) * contrastBoost + 128).clamp(0.0, 255.0);

      final double lum = 0.299 * r + 0.587 * g + 0.114 * b;
      r = (lum + (r - lum) * satBoost).clamp(0.0, 255.0);
      g = (lum + (g - lum) * satBoost).clamp(0.0, 255.0);
      b = (lum + (b - lum) * satBoost).clamp(0.0, 255.0);
    }

    // Custom Sliders
    if (params.brightness != 0.0) {
      r = (r + params.brightness).clamp(0.0, 255.0);
      g = (g + params.brightness).clamp(0.0, 255.0);
      b = (b + params.brightness).clamp(0.0, 255.0);
    }
    if (params.warmth != 0.0) {
      r = (r + params.warmth).clamp(0.0, 255.0);
      b = (b - params.warmth).clamp(0.0, 255.0);
    }
    if (params.contrast != 0.0) {
      final double cFactor = 1.0 + params.contrast;
      r = ((r - 128) * cFactor + 128).clamp(0.0, 255.0);
      g = ((g - 128) * cFactor + 128).clamp(0.0, 255.0);
      b = ((b - 128) * cFactor + 128).clamp(0.0, 255.0);
    }

    p
      ..r = r.round()
      ..g = g.round()
      ..b = b.round();
  }

  // 4. Single Thresholded Sharpness Pass (Pampalinaw ng mata at detalye)
  final double finalSharpAmount =
      (sharpAmount + params.sharpness).clamp(0.0, 1.4);
  if (finalSharpAmount > 0.05) {
    final baseIter = src.iterator;
    final softIter = smoothed.iterator;
    while (baseIter.moveNext() && softIter.moveNext()) {
      final bp = baseIter.current;
      final sp = softIter.current;
      final double diffR = bp.r.toDouble() - sp.r.toDouble();
      final double diffG = bp.g.toDouble() - sp.g.toDouble();
      final double diffB = bp.b.toDouble() - sp.b.toDouble();
      final double mag = (diffR.abs() + diffG.abs() + diffB.abs()) / 3.0;
      if (mag > 14.0) {
        bp
          ..r = (bp.r + diffR * finalSharpAmount).round().clamp(0, 255)
          ..g = (bp.g + diffG * finalSharpAmount).round().clamp(0, 255)
          ..b = (bp.b + diffB * finalSharpAmount).round().clamp(0, 255);
      }
    }
  }

  // 5. Strength Blend
  if (s < 0.99) {
    final origIter = smoothed.iterator;
    final outIter = src.iterator;
    while (origIter.moveNext() && outIter.moveNext()) {
      final op = origIter.current;
      final ep = outIter.current;
      ep
        ..r = (op.r * (1 - s) + ep.r * s).round().clamp(0, 255)
        ..g = (op.g * (1 - s) + ep.g * s).round().clamp(0, 255)
        ..b = (op.b * (1 - s) + ep.b * s).round().clamp(0, 255);
    }
  }
  return Uint8List.fromList(img.encodeJpg(src, quality: 94));
}

Uint8List _buildBeforeAfterCollageIsolate(List<Uint8List> pair) {
  final img.Image? orig = img.decodeImage(pair[0]);
  final img.Image? enhanced = img.decodeImage(pair[1]);
  if (orig == null || enhanced == null) return pair[1];

  const int targetH = 1000;
  final img.Image left = img.copyResize(orig, height: targetH);
  final img.Image right = img.copyResize(enhanced, height: targetH);

  const int dividerW = 8;
  final int totalW = left.width + dividerW + right.width;
  final img.Image canvas = img.Image(width: totalW, height: targetH);

  // Fill gold divider background
  img.fill(canvas, color: img.ColorRgb8(255, 215, 0));

  // Composite Left (Before) & Right (After)
  img.compositeImage(canvas, left, dstX: 0, dstY: 0);
  img.compositeImage(canvas, right, dstX: left.width + dividerW, dstY: 0);

  // Dark label badges sa itaas
  img.fillRect(canvas,
      x1: 16, y1: 16, x2: 155, y2: 56, color: img.ColorRgb8(20, 20, 20));
  img.drawString(canvas, 'BEFORE',
      font: img.arial24, x: 28, y: 24, color: img.ColorRgb8(220, 220, 220));

  final int rightBadgeX = left.width + dividerW + 16;
  img.fillRect(canvas,
      x1: rightBadgeX,
      y1: 16,
      x2: rightBadgeX + 175,
      y2: 56,
      color: img.ColorRgb8(20, 20, 20));
  img.drawString(canvas, 'PRO HD',
      font: img.arial24,
      x: rightBadgeX + 14,
      y: 24,
      color: img.ColorRgb8(255, 215, 0));

  return Uint8List.fromList(img.encodeJpg(canvas, quality: 94));
}

Uint8List _buildPolaroidFrameIsolate(Map<String, dynamic> args) {
  final Uint8List rawBytes = args['bytes'] as Uint8List;
  final String caption = args['caption'] as String;
  final img.Image? photo = img.decodeImage(rawBytes);
  if (photo == null) return rawBytes;

  const int targetW = 900;
  final img.Image resized = img.copyResize(photo, width: targetW);

  const int sidePad = 48;
  const int topPad = 48;
  const int bottomPad = 175;

  final int canvasW = resized.width + (sidePad * 2);
  final int canvasH = resized.height + topPad + bottomPad;
  final img.Image polaroid = img.Image(width: canvasW, height: canvasH);

  // Classic warm off-white Polaroid paper background
  img.fill(polaroid, color: img.ColorRgb8(248, 246, 240));

  // Subtle inner shadow border
  img.fillRect(
    polaroid,
    x1: sidePad - 3,
    y1: topPad - 3,
    x2: sidePad + resized.width + 3,
    y2: topPad + resized.height + 3,
    color: img.ColorRgb8(215, 212, 205),
  );

  // Paste photo
  img.compositeImage(polaroid, resized, dstX: sidePad, dstY: topPad);

  // Caption & Date stamp sa ibaba
  img.drawString(
    polaroid,
    caption,
    font: img.arial24,
    x: sidePad + 8,
    y: topPad + resized.height + 48,
    color: img.ColorRgb8(45, 45, 48),
  );

  img.drawString(
    polaroid,
    'PITIK KO STUDIO',
    font: img.arial24,
    x: sidePad + 8,
    y: topPad + resized.height + 92,
    color: img.ColorRgb8(155, 130, 60),
  );

  return Uint8List.fromList(img.encodeJpg(polaroid, quality: 95));
}

// =========================================================================
// STEP 6: Blend with original based on Strength Slider

// ============================================================================
// DEEP CLOUD AI PHOTO RESTORATION SERVICE (SCRATCH/TEAR & FACE RECONSTRUCTION)
class SettingsAndProTab extends StatefulWidget {
  final int? totalShots;
  final VoidCallback? onClearVault;

  const SettingsAndProTab({
    super.key,
    this.totalShots,
    this.onClearVault,
  });

  @override
  State<SettingsAndProTab> createState() => _SettingsAndProTabState();
}

class _SettingsAndProTabState extends State<SettingsAndProTab> {
  final TextEditingController _hfTokenCtrl = TextEditingController();
  bool _obscureToken = true;

  @override
  void initState() {
    super.initState();
    _loadToken();
  }

  @override
  void dispose() {
    _hfTokenCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadToken() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _hfTokenCtrl.text = prefs.getString('hf_token') ?? '';
    });
  }

  Future<void> _saveToken() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('hf_token', _hfTokenCtrl.text.trim());
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Na-save na ang Hugging Face API Token!'),
        backgroundColor: Colors.green,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: AppBar(
        title: const Text('SETTINGS & NEURAL AI',
            style: TextStyle(
                color: Color(0xFFFFD700),
                fontWeight: FontWeight.bold,
                fontSize: 16)),
        centerTitle: true,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Hugging Face Token Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF1E1E1E),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                  color: const Color(0xFFFFD700).withValues(alpha: 0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.auto_awesome,
                        color: Color(0xFF00E676), size: 20),
                    SizedBox(width: 8),
                    Text(
                      'Hugging Face Free AI Token',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  'I-paste ang iyong libreng hf_... token para sa photorealistic face restoration sa AI Studio.',
                  style: TextStyle(color: Colors.white54, fontSize: 12),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _hfTokenCtrl,
                  obscureText: _obscureToken,
                  style: const TextStyle(fontSize: 13),
                  decoration: InputDecoration(
                    hintText: 'hf_xxxxxxxxxxxxxxxxxxxx',
                    filled: true,
                    fillColor: Colors.black26,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12)),
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: Icon(
                            _obscureToken
                                ? Icons.visibility_off
                                : Icons.visibility,
                            color: Colors.white54,
                            size: 20,
                          ),
                          onPressed: () =>
                              setState(() => _obscureToken = !_obscureToken),
                        ),
                        IconButton(
                          icon: const Icon(Icons.save_rounded,
                              color: Color(0xFFFFD700)),
                          onPressed: _saveToken,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _saveToken,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFFFD700),
                      foregroundColor: Colors.black,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.check_circle_rounded, size: 18),
                    label: const Text('SAVE API TOKEN',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ),

          // Vault Stats & Clear Card (Lalabas lang kapag may naipasa na totalShots)
          if (widget.totalShots != null) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF1E1E1E),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white12),
              ),
              child: Column(
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.photo_library_rounded,
                        color: Color(0xFFFFD700)),
                    title: const Text('Total Saved Photos sa Vault'),
                    trailing: Text(
                      '${widget.totalShots}',
                      style: const TextStyle(
                          color: Color(0xFFFFD700),
                          fontWeight: FontWeight.bold,
                          fontSize: 16),
                    ),
                  ),
                  if (widget.onClearVault != null) ...[
                    const Divider(color: Colors.white12),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed:
                            widget.totalShots == 0 ? null : widget.onClearVault,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.redAccent,
                          side: const BorderSide(color: Colors.redAccent),
                        ),
                        icon: const Icon(Icons.delete_forever_rounded),
                        label: const Text('CLEAR ALL VAULT PHOTOS'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ============================================================================
// SAFE & NATURAL VINTAGE FILM COLOR GRADING (WALANG SOLARIZATION / OVERFLOW)
// ============================================================================
img.Image applyCleanVintageFilter(
  img.Image src,
  String filterName, {
  bool portraitBokeh = false,
  bool beautySmooth = false,
  bool prismGlow = false,
  bool cinemaBars = false,
  Offset faceCenterNorm = const Offset(0.5, 0.45),
}) {
  final int w = src.width;
  final int h = src.height;

  // 1. BEAUTY SKIN SMOOTH (Edge-preserving skin softening)
  if (beautySmooth) {
    final img.Image softSkin = img.gaussianBlur(img.Image.from(src), radius: 2);
    final origPx = src.iterator;
    final softPx = softSkin.iterator;
    while (origPx.moveNext() && softPx.moveNext()) {
      final op = origPx.current;
      final sp = softPx.current;
      final double diff =
          ((op.r - sp.r).abs() + (op.g - sp.g).abs() + (op.b - sp.b).abs()) /
              3.0;
      if (diff < 24.0) {
        final double weight = 0.55 * (1.0 - (diff / 24.0));
        op
          ..r = (op.r * (1 - weight) + sp.r * weight).round().clamp(0, 255)
          ..g = (op.g * (1 - weight) + sp.g * weight).round().clamp(0, 255)
          ..b = (op.b * (1 - weight) + sp.b * weight).round().clamp(0, 255);
      }
    }
  }

  // 2. PORTRAIT BOKEH BLUR (Malinaw ang mukha, blurred ang background)
  if (portraitBokeh) {
    final img.Image bgBlur = img.gaussianBlur(img.Image.from(src), radius: 9);
    final double cx = faceCenterNorm.dx.clamp(0.2, 0.8) * w;
    final double cy = faceCenterNorm.dy.clamp(0.2, 0.8) * h;
    final double rx = w * 0.32;
    final double ry = h * 0.36;

    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        final double dx = (x - cx) / rx;
        final double dy = (y - cy) / ry;
        final double dist = dx * dx + dy * dy;
        if (dist > 0.65) {
          final double blend = ((dist - 0.65) / 1.1).clamp(0.0, 1.0);
          final p = src.getPixel(x, y);
          final bp = bgBlur.getPixel(x, y);
          p
            ..r = (p.r * (1 - blend) + bp.r * blend).round()
            ..g = (p.g * (1 - blend) + bp.g * blend).round()
            ..b = (p.b * (1 - blend) + bp.b * blend).round();
        }
      }
    }
  }

  // 3. SOFT DREAMY BLOOM (Para sa Korean Glow & Golden Hour)
  img.Image? bloomLayer;
  if (filterName == 'Soft Korean Glow' || filterName == 'Golden Hour') {
    bloomLayer = img.gaussianBlur(img.Image.from(src), radius: 6);
  }

  final origIter = src.iterator;
  final bloomIter = bloomLayer?.iterator;

  while (origIter.moveNext()) {
    final pixel = origIter.current;
    double r = pixel.r.toDouble();
    double g = pixel.g.toDouble();
    double b = pixel.b.toDouble();

    if (bloomIter != null && bloomIter.moveNext()) {
      final bp = bloomIter.current;
      r = r * 0.78 + bp.r * 0.22;
      g = g * 0.78 + bp.g * 0.22;
      b = b * 0.78 + bp.b * 0.22;
    }

    if (filterName == 'Clean Vivid Pro') {
      r = ((r - 128) * 1.12 + 128 + 5).clamp(4, 253);
      g = ((g - 128) * 1.12 + 128 + 5).clamp(4, 253);
      b = ((b - 128) * 1.14 + 128 + 7).clamp(4, 253);
    } else if (filterName == 'Soft Korean Glow') {
      r = ((r - 128) * 1.03 + 128 + 14).clamp(12, 254);
      g = ((g - 128) * 1.03 + 128 + 13).clamp(12, 254);
      b = ((b - 128) * 1.04 + 128 + 15).clamp(14, 254);
    } else if (filterName == 'Golden Hour') {
      r = ((r - 128) * 1.14 + 128 + 16).clamp(8, 253);
      g = ((g - 128) * 1.08 + 128 + 7).clamp(8, 250);
      b = ((b - 128) * 0.92 + 128 - 4).clamp(10, 240);
    } else if (filterName == 'Teal & Orange') {
      final lum = 0.299 * r + 0.587 * g + 0.114 * b;
      if (lum < 120) {
        r = (r * 0.90).clamp(6, 250);
        g = (g * 1.03 + 4).clamp(6, 250);
        b = (b * 1.14 + 10).clamp(10, 252);
      } else {
        r = (r * 1.12 + 8).clamp(10, 253);
        g = (g * 1.03 + 2).clamp(10, 250);
        b = (b * 0.90).clamp(8, 245);
      }
    } else if (filterName == 'Matte Moody') {
      r = ((r - 128) * 0.92 + 128 + 12).clamp(18, 242);
      g = ((g - 128) * 0.93 + 128 + 12).clamp(18, 242);
      b = ((b - 128) * 0.96 + 128 + 15).clamp(22, 245);
    } else if (filterName.contains('Noir')) {
      final lum = 0.299 * r + 0.587 * g + 0.114 * b;
      final c = ((lum - 128) * 1.15 + 128 + 8).clamp(12, 248).toDouble();
      r = c;
      g = c;
      b = c;
    } else if (filterName.contains('Sepia')) {
      final nr = (r * 0.393 + g * 0.769 + b * 0.189) * 1.04 + 10;
      final ng = (r * 0.349 + g * 0.686 + b * 0.168) * 1.00 + 6;
      final nb = (r * 0.272 + g * 0.534 + b * 0.131) * 0.88 + 8;
      r = nr.clamp(10, 250);
      g = ng.clamp(10, 245);
      b = nb.clamp(12, 235);
    } else if (filterName.contains('Fuji')) {
      r = ((r - 128) * 1.06 + 128 + 4).clamp(10, 250);
      g = ((g - 128) * 1.08 + 128 + 9).clamp(12, 252);
      b = ((b - 128) * 1.05 + 128 + 10).clamp(14, 252);
    } else {
      r = ((r - 128) * 1.07 + 128 + 14).clamp(14, 252);
      g = ((g - 128) * 1.05 + 128 + 8).clamp(12, 248);
      b = ((b - 128) * 0.96 + 128 + 6).clamp(16, 238);
    }

    pixel
      ..r = r.toInt()
      ..g = g.toInt()
      ..b = b.toInt();
  }

  // 4. PRISM / SUNSET LIGHT LEAK OVERLAY
  if (prismGlow) {
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        final double diag = 1.0 - ((x / w) * 0.65 + (y / h) * 0.35);
        if (diag > 0.15) {
          final double glow = (diag - 0.15) * 0.42;
          final p = src.getPixel(x, y);
          p
            ..r = (p.r + 255 * glow * 0.65).round().clamp(0, 255)
            ..g = (p.g + 165 * glow * 0.45).round().clamp(0, 255)
            ..b = (p.b + 190 * glow * 0.30).round().clamp(0, 255);
        }
      }
    }
  }

  // 5. CINEMA 2.39:1 LETTERBOX BARS
  if (cinemaBars) {
    final int barH = (h * 0.11).round();
    img.fillRect(src,
        x1: 0, y1: 0, x2: w, y2: barH, color: img.ColorRgb8(0, 0, 0));
    img.fillRect(src,
        x1: 0, y1: h - barH, x2: w, y2: h, color: img.ColorRgb8(0, 0, 0));
  }

  if (filterName != 'Clean Vivid Pro' && filterName != 'Soft Korean Glow') {
    img.vignette(src, start: 0.75, end: 0.98, amount: 0.38);
  }
  return src;
}
