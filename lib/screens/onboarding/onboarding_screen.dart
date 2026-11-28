import 'package:flutter/material.dart';
import 'role_selection_page.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _pageController = PageController();
  int _currentPage = 0;

  final List<OnboardingData> _pages = [
    OnboardingData(
      title: 'Fix your\ncar\nEverywhere',
      description:
          'Find reliable mechanics and garages nearby in just a few taps.',
      image: 'assets/first.jpg',
      textColor: Colors.white,
      textAlign: TextAlign.left,
    ),
    OnboardingData(
      title: 'Find Nearby\nGarage',
      description:
          'Locate the best rated workshops in your local area quickly.',
      image: 'assets/second.jpg',
      textColor: Colors.white,
      textAlign: TextAlign.left,
    ),
    OnboardingData(
      title: 'Roadside\nServices',
      description:
          'Get immediate help wherever you are with our 24/7 assistance.',
      image: 'assets/first.jpg',
      textColor: Colors.white,
      textAlign: TextAlign.left,
    ),
    OnboardingData(
      title: 'Fast and reliable \noil replacement',
      description:
          'Keep your engine running smoothly with our expert oil services.',
      image: 'assets/fourth.jpg',
      textColor: Colors.white,
      textAlign: TextAlign.left,
    ),
    OnboardingData(
      title: 'Ensure your safety on the road',
      description:
          'Regular maintenance checks to keep you and your family safe.',
      image: 'assets/five.png',
      textColor: Colors.white,
      textAlign: TextAlign.left,
    ),
    OnboardingData(
      title: 'Identify vehicle issues quickly',
      description: 'Professional diagnostics to find and fix problems fast.',
      image: 'assets/six.jpg',
      textColor: Colors.white,
      textAlign: TextAlign.left,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          PageView.builder(
            controller: _pageController,
            onPageChanged: (index) => setState(() => _currentPage = index),
            itemCount: _pages.length,
            itemBuilder: (context, index) {
              return _buildPage(_pages[index]);
            },
          ),
          Positioned(
            top: 60,
            right: 20,
            child: TextButton(
              onPressed: () => _navigateToLogin(),
              child: Text(
                'Skip',
                style: TextStyle(
                  color: _pages[_currentPage].textColor.withOpacity(0.7),
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
          Positioned(
            bottom: 60,
            left: 20,
            right: 20,
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(
                    _pages.length,
                    (index) => _buildIndicator(index),
                  ),
                ),
                const SizedBox(height: 48),
                ElevatedButton(
                  onPressed: () {
                    if (_currentPage == _pages.length - 1) {
                      _navigateToLogin();
                    } else {
                      _pageController.nextPage(
                        duration: const Duration(milliseconds: 400),
                        curve: Curves.easeInOut,
                      );
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.pinkAccent,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 40,
                      vertical: 15,
                    ),
                  ),
                  child: Text(
                    _currentPage == _pages.length - 1 ? 'Get Started' : 'Next',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _navigateToLogin() {
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (context) => const RoleSelectionPage()),
    );
  }

  Widget _buildIndicator(int index) {
    bool isSelected = _currentPage == index;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      margin: const EdgeInsets.symmetric(horizontal: 4),
      height: 8,
      width: isSelected ? 24 : 8,
      decoration: BoxDecoration(
        color: isSelected
            ? Colors.pinkAccent
            : _pages[_currentPage].textColor.withOpacity(0.2),
        borderRadius: BorderRadius.circular(4),
      ),
    );
  }

  Widget _buildPage(OnboardingData data) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.asset(data.image, fit: BoxFit.cover),
        if (data.textColor == Colors.white)
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withOpacity(0.3),
                  Colors.black.withOpacity(0.5),
                  const Color(0xFF010813),
                ],
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 30),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: data.textAlign == TextAlign.left
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.end,
            children: [
              const SizedBox(height: 100),
              Text(
                data.title,
                textAlign: data.textAlign,
                style: TextStyle(
                  color: data.textColor,
                  fontSize: 42,
                  fontWeight: FontWeight.w900,
                  height: 1.1,
                  letterSpacing: -1,
                  shadows: [
                    if (data.textColor == Colors.white)
                      const Shadow(
                        offset: Offset(2.0, 2.0),
                        blurRadius: 3.0,
                        color: Colors.black45,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(
                data.description,
                textAlign: data.textAlign,
                style: TextStyle(
                  color: data.textColor.withOpacity(0.7),
                  fontSize: 16,
                  height: 1.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class OnboardingData {
  final String title;
  final String description;
  final String image;
  final Color textColor;
  final TextAlign textAlign;

  OnboardingData({
    required this.title,
    required this.description,
    required this.image,
    required this.textColor,
    required this.textAlign,
  });
}
