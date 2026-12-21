import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'community/community_config.dart';
import 'monetization/monetization_config.dart';
import 'models/piece.dart' show PieceColor;
import 'models/rule_mode.dart';
import 'providers/community_auth_provider.dart';
import 'providers/monetization_provider.dart';
import 'providers/settings_provider.dart';
import 'screens/beginner_screen.dart';
import 'screens/community_puzzle_list_screen.dart';
import 'screens/custom_puzzle_editor_screen.dart';
import 'screens/game_screen.dart' show GameMode, GameScreen;
import 'screens/puzzle_list_screen.dart';
import 'screens/random_puzzle_screen.dart';
import 'screens/settings_screen.dart';
import 'services/monetization_service.dart';
import 'services/random_puzzle_service.dart';
import 'services/settings_service.dart';
import 'services/sound_manager.dart';
import 'theme/janggi_skin.dart';
import 'widgets/ad_banner_slot.dart';
import 'widgets/daily_puzzle_card.dart';

const bool kAutoAiTest =
    bool.fromEnvironment('AUTO_AI_TEST', defaultValue: false);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (CommunityConfig.isSupabaseConfigured) {
    try {
      await Supabase.initialize(
        url: CommunityConfig.supabaseUrl,
        anonKey: CommunityConfig.supabaseAnonKey,
      );
      CommunityConfig.isSupabaseInitialized = true;
    } catch (error) {
      debugPrint('Supabase initialization failed: $error');
    }
  }

  final settingsService = SettingsService();
  await settingsService.init();

  SoundManager().setSoundEnabled(settingsService.soundEnabled);
  SoundManager().setVolume(settingsService.soundVolume);
  RandomPuzzleService.warmUp();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => SettingsProvider(settingsService),
        ),
        ChangeNotifierProvider(
          create: (_) => MonetizationProvider(MonetizationService())..init(),
        ),
        ChangeNotifierProvider(
          create: (_) => CommunityAuthProvider(),
        ),
      ],
      child: const MyApp(),
    ),
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    SoundManager().setSoundEnabled(settings.soundEnabled);
    SoundManager().setVolume(settings.soundVolume);

    return MaterialApp(
      title: '장기 한수 (Janggi Hansu)',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF3E2723),
          brightness: Brightness.light,
        ),
        fontFamily: JanggiSkin.displayFontFamily,
        appBarTheme: const AppBarTheme(
          titleTextStyle: TextStyle(
            fontFamily: JanggiSkin.displayFontFamily,
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
        useMaterial3: true,
      ),
      home: kAutoAiTest
          ? GameScreen(
              gameMode: GameMode.vsAI,
              aiDifficulty: 5,
              aiColor: PieceColor.red,
              ruleMode: settings.ruleMode,
            )
          : const MainMenu(),
    );
  }
}

class MainMenu extends StatelessWidget {
  const MainMenu({super.key});

  @override
  Widget build(BuildContext context) {
    const showMenuBanner = MonetizationConfig.enableMainMenuBanner;
    final settings = context.watch<SettingsProvider>();
    final monetization = context.watch<MonetizationProvider>();
    final aiDifficulty =
        monetization.enforceDifficultyLimit(settings.aiDifficulty);
    final aiThinkingTime =
        monetization.enforceThinkingTimeLimit(settings.aiThinkingTime);

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          image: DecorationImage(
            image: AssetImage('assets/images/background.jpg'),
            fit: BoxFit.cover,
          ),
        ),
        child: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                child: Center(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      16,
                      16,
                      showMenuBanner ? 104 : 16,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _buildTitle(context),
                        const SizedBox(height: 20),
                        const DailyPuzzleCard(),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 48),
                            foregroundColor: const Color(0xFFFFDF9B),
                            backgroundColor: const Color(0xF51E1712),
                            side: const BorderSide(color: Color(0xFFBF9755)),
                          ),
                          icon: const Icon(Icons.school_outlined),
                          label: const Text('장기 입문 · 2분 실습'),
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => BeginnerScreen(
                                ruleMode: settings.ruleMode,
                                pieceSkin: settings.pieceSkin,
                                boardSkin: settings.boardSkin,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        _buildMenuButton(
                          context: context,
                          label: 'AI 대국',
                          icon: Icons.smart_toy,
                          gradientColors: const [
                            Color(0xFF0A4D68),
                            Color(0xFF05161A),
                          ],
                          neonColor: const Color(0xFF00D9FF),
                          onTap: () {
                            _showAiGameOptions(
                              context: context,
                              aiDifficulty: aiDifficulty,
                              aiThinkingTime: aiThinkingTime,
                              ruleMode: settings.ruleMode,
                            );
                          },
                        ),
                        const SizedBox(height: 16),
                        _buildMenuButton(
                          context: context,
                          label: '오프라인 대국',
                          icon: Icons.people,
                          gradientColors: const [
                            Color(0xFF0A4D1A),
                            Color(0xFF051A08),
                          ],
                          neonColor: const Color(0xFF00FF88),
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => GameScreen(
                                  gameMode: GameMode.twoPlayer,
                                  ruleMode: settings.ruleMode,
                                  showInGameSetup: true,
                                ),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 16),
                        _buildMenuButton(
                          context: context,
                          label: '일일 묘수풀이',
                          icon: Icons.casino,
                          gradientColors: const [
                            Color(0xFF5C2E00),
                            Color(0xFF201004),
                          ],
                          neonColor: const Color(0xFFFFC857),
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) =>
                                    const RandomPuzzleScreen(),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 16),
                        _buildMenuButton(
                          context: context,
                          label: '묘수풀이',
                          icon: Icons.extension,
                          gradientColors: const [
                            Color(0xFF4D0A68),
                            Color(0xFF1A0522),
                          ],
                          neonColor: const Color(0xFFD900FF),
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => const PuzzleListScreen(),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 16),
                        _buildMenuButton(
                          context: context,
                          label: '문제 공유소',
                          icon: Icons.public,
                          gradientColors: const [
                            Color(0xFF20423B),
                            Color(0xFF071B18),
                          ],
                          neonColor: const Color(0xFF4DFFD2),
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) =>
                                    const CommunityPuzzleListScreen(),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 16),
                        _buildMenuButton(
                          context: context,
                          label: '설정',
                          icon: Icons.settings,
                          gradientColors: const [
                            Color(0xFF4D2A0A),
                            Color(0xFF1A1005),
                          ],
                          neonColor: const Color(0xFFFF9900),
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => const SettingsScreen(),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (showMenuBanner)
                const Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(12, 4, 12, 8),
                    child: AdBannerSlot(placement: AdBannerPlacement.menu),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showAiGameOptions({
    required BuildContext context,
    required int aiDifficulty,
    required int aiThinkingTime,
    required RuleMode ruleMode,
  }) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFFF8EFE2),
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.play_arrow),
                  title: const Text('새 AI 대국'),
                  subtitle: const Text('처음 배치에서 AI와 대국합니다.'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => GameScreen(
                          gameMode: GameMode.vsAI,
                          aiDifficulty: aiDifficulty,
                          aiThinkingTimeSec: aiThinkingTime,
                          aiColor: PieceColor.red,
                          ruleMode: ruleMode,
                          showInGameSetup: true,
                        ),
                      ),
                    );
                  },
                ),
                const Divider(height: 8),
                ListTile(
                  leading: const Icon(Icons.dashboard_customize),
                  title: const Text('배치 이어하기'),
                  subtitle: const Text('원하는 판을 놓고 그 자리에서 AI와 이어둡니다.'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => const CustomPuzzleEditorScreen(
                          mode: CustomPuzzleEditorMode.aiContinue,
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTitle(BuildContext context) {
    final titleSize =
        (MediaQuery.sizeOf(context).width * 0.12).clamp(40.0, 60.0);
    final subtitleSize =
        (MediaQuery.sizeOf(context).width * 0.06).clamp(20.0, 28.0);

    return Column(
      children: [
        Text(
          '장기 한수',
          style: TextStyle(
            fontSize: titleSize,
            fontWeight: FontWeight.bold,
            color: Colors.white,
            shadows: [
              Shadow(
                offset: const Offset(0, 4),
                blurRadius: 12,
                color: Colors.black.withValues(alpha: 0.8),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Janggi Hansu',
          style: TextStyle(
            fontSize: subtitleSize,
            fontWeight: FontWeight.w300,
            color: Colors.white70,
            letterSpacing: 2,
          ),
        ),
      ],
    );
  }

  Widget _buildMenuButton({
    required BuildContext context,
    required String label,
    required IconData icon,
    required List<Color> gradientColors,
    required Color neonColor,
    required VoidCallback onTap,
  }) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final buttonWidth = (screenWidth * 0.85).clamp(280.0, 320.0);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(50),
      child: Container(
        width: buttonWidth,
        height: 65,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: gradientColors,
          ),
          borderRadius: BorderRadius.circular(50),
          border: Border.all(color: neonColor, width: 2.5),
          boxShadow: [
            BoxShadow(
              color: neonColor.withValues(alpha: 0.5),
              blurRadius: 15,
              spreadRadius: 1,
            ),
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 30, color: neonColor),
            const SizedBox(width: 12),
            Text(
              label,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: neonColor,
                letterSpacing: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
