import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../homepage/add_garage_page.dart';
import '../../auth/login_page.dart';
import '../homepage/garage_details_page.dart';
import '../../../models/garage.dart';

class GarageOwnerHomePage extends StatefulWidget {
  const GarageOwnerHomePage({super.key});

  @override
  State<GarageOwnerHomePage> createState() => _GarageOwnerHomePageState();
}

class _GarageOwnerHomePageState extends State<GarageOwnerHomePage> {
  final user = FirebaseAuth.instance.currentUser;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF010813),
      appBar: AppBar(
        title: const Text(
          'Garage Management',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.logout_rounded, color: Colors.white),
            onPressed: () async {
              await FirebaseAuth.instance.signOut();
              if (mounted) {
                Navigator.pushReplacement(
                  context,
                  MaterialPageRoute(builder: (context) => const LoginPage()),
                );
              }
            },
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Welcome, ${user?.displayName ?? 'Partner'} 👋',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Manage your business and track requests.',
              style: TextStyle(color: Colors.white54, fontSize: 16),
            ),
            const SizedBox(height: 32),

            // Stats Row from Live Data
            StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('garages')
                  .where('ownerId', isEqualTo: user?.uid)
                  .snapshots(),
              builder: (context, snapshot) {
                int garageCount = snapshot.data?.docs.length ?? 0;
                return Row(
                  children: [
                    _buildStatCard(
                      garageCount.toString(),
                      'My Garages',
                      Icons.garage_rounded,
                      Colors.orangeAccent,
                    ),
                    const SizedBox(width: 16),
                    _buildStatCard(
                      '0',
                      'Active Requests',
                      Icons.pending_actions_rounded,
                      Colors.greenAccent,
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 32),

            _buildSectionTitle('Quick Actions'),
            const SizedBox(height: 16),
            _buildActionCard(
              'Add New Garage',
              'Register a new workshop to the platform',
              Icons.add_business_rounded,
              Colors.pinkAccent,
              () => Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const AddGaragePage()),
              ),
            ),
            const SizedBox(height: 16),
            _buildActionCard(
              'View Bookings',
              'Check your customer appointments',
              Icons.calendar_month_rounded,
              Colors.blueAccent,
              () {},
            ),

            const SizedBox(height: 32),
            _buildSectionTitle('Your Registered Garages'),
            const SizedBox(height: 16),

            // Real List of Garages from Firestore
            StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('garages')
                  .where('ownerId', isEqualTo: user?.uid)
                  .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(
                    child: CircularProgressIndicator(color: Colors.pinkAccent),
                  );
                }

                if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                  return Container(
                    padding: const EdgeInsets.all(32),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1A1F2B),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.05),
                      ),
                    ),
                    child: const Center(
                      child: Column(
                        children: [
                          Icon(
                            Icons.garage_rounded,
                            size: 48,
                            color: Colors.white24,
                          ),
                          SizedBox(height: 16),
                          Text(
                            'No garages registered yet',
                            style: TextStyle(
                              color: Colors.white38,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return Column(
                  children: snapshot.data!.docs.map((doc) {
                    final data = doc.data() as Map<String, dynamic>;
                    final garage = Garage(
                      id: doc.id,
                      name: data['name'] ?? 'Unnamed',
                      rating: data['rating']?.toString() ?? '5.0',
                      distance: '--', // Not applicable for owner
                      status: data['status'] ?? 'Active',
                      imagePath: 'assets/first.jpg',
                      photoUrl: data['imageUrl'],
                      isOpen: data['isOpen'] ?? true,
                      latitude: data['latitude'] ?? 0.0,
                      longitude: data['longitude'] ?? 0.0,
                      phoneNumber: data['phoneNumber'],
                      socialMedia: data['socialMedia'],
                    );
                    return _buildGarageManagementCard(garage);
                  }).toList(),
                );
              },
            ),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  Widget _buildGarageManagementCard(Garage garage) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1F2B),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: garage.photoUrl != null
                ? Image.network(
                    garage.photoUrl!,
                    width: 80,
                    height: 80,
                    fit: BoxFit.cover,
                  )
                : Image.asset(
                    garage.imagePath,
                    width: 80,
                    height: 80,
                    fit: BoxFit.cover,
                  ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  garage.name,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(Icons.star_rounded, color: Colors.amber, size: 16),
                    const SizedBox(width: 4),
                    Text(
                      garage.rating,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      garage.isOpen ? 'ONLINE' : 'OFFLINE',
                      style: TextStyle(
                        color: garage.isOpen
                            ? Colors.greenAccent
                            : Colors.redAccent,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _buildMiniAction(
                      Icons.edit_rounded,
                      Colors.blueAccent,
                      () {},
                    ),
                    const SizedBox(width: 8),
                    _buildMiniAction(
                      Icons.bar_chart_rounded,
                      Colors.purpleAccent,
                      () {},
                    ),
                    const SizedBox(width: 8),
                    _buildMiniAction(
                      Icons.visibility_rounded,
                      Colors.white38,
                      () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) =>
                                GarageDetailsPage(garage: garage),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
          Switch.adaptive(
            value: garage.isOpen,
            activeThumbColor: Colors.greenAccent,
            onChanged: (val) {
              FirebaseFirestore.instance
                  .collection('garages')
                  .doc(garage.id)
                  .update({'isOpen': val});
            },
          ),
        ],
      ),
    );
  }

  Widget _buildMiniAction(IconData icon, Color color, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(icon, color: color, size: 16),
      ),
    );
  }

  Widget _buildStatCard(
    String value,
    String label,
    IconData icon,
    Color color,
  ) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: const Color(0xFF1A1F2B),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 28),
            const SizedBox(height: 16),
            Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white38,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Text(
      title,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 18,
        fontWeight: FontWeight.bold,
      ),
    );
  }

  Widget _buildActionCard(
    String title,
    String subtitle,
    IconData icon,
    Color color,
    VoidCallback onTap,
  ) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF1A1F2B),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white.withValues(alpha: 0.03)),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: color, size: 24),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(color: Colors.white38, fontSize: 12),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.arrow_forward_ios_rounded,
              color: Colors.white24,
              size: 16,
            ),
          ],
        ),
      ),
    );
  }
}
