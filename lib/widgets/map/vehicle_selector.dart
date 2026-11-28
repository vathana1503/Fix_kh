import 'package:flutter/material.dart';

class VehicleSelector extends StatelessWidget {
  final List<Map<String, dynamic>> vehicles;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  const VehicleSelector({
    super.key,
    required this.vehicles,
    required this.selectedIndex,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: List.generate(vehicles.length, (index) {
        final vehicle = vehicles[index];
        final selected = selectedIndex == index;

        return GestureDetector(
          onTap: () => onSelected(index),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeInOut,
            child: Column(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: selected
                        ? Colors.blue.withOpacity(0.15)
                        : Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected ? Colors.blue : Colors.grey.shade300,
                      width: selected ? 2 : 1,
                    ),
                  ),
                  child: Icon(
                    vehicle['icon'],
                    size: 24,
                    color: selected ? Colors.blue : Colors.grey,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  vehicle['label'],
                  style: TextStyle(
                    fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                    color: selected ? Colors.blue : Colors.grey,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        );
      }),
    );
  }
}
