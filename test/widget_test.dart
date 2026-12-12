import 'package:flutter_test/flutter_test.dart';
import 'package:nkoteng_farm_app/models/building.dart';
import 'package:nkoteng_farm_app/models/user_profile.dart';
import 'package:nkoteng_farm_app/utils/units.dart';

void main() {
  group('Unites de conditionnement', () {
    test('Un carton contient douze alveoles', () {
      expect(Units.cartonsToAlveoles(1), 12);
      expect(Units.cartonsToAlveoles(2), 24);
    });

    test('Une alveole contient trente oeufs', () {
      expect(Units.alveolesToEggs(1), 30);
      expect(Units.alveolesToEggs(12), 360);
    });

    test('Decomposition en cartons et alveoles restantes', () {
      expect(Units.alveolesToFullCartons(25), 2);
      expect(Units.alveolesRemainder(25), 1);
    });

    test('Stock nul', () {
      expect(Units.alveolesToFullCartons(0), 0);
      expect(Units.alveolesRemainder(0), 0);
      expect(Units.formatCartonsAlveoles(0), '0');
    });
  });

  group('Batiments', () {
    test('Lecture des champs du batiment', () {
      final building = Building.fromFirestore('B1', {
        'name': 'Batiment 1',
        'capacity': 2000,
      });
      expect(building.id, 'B1');
      expect(building.name, 'Batiment 1');
      expect(building.capacity, 2000);
    });

    test('Valeurs par defaut en absence de champs', () {
      final building = Building.fromFirestore('B2', {});
      expect(building.name, '');
      expect(building.capacity, 0);
    });
  });

  group('Profils utilisateurs - modele local', () {
    test('Les quatre roles sont distingues', () {
      for (final role in ['ADMIN', 'FERMIER', 'VETERINAIRE', 'DEPOT']) {
        final profile = UserProfile.fromMap(
          uid: 'test-user',
          farmId: 'test-farm',
          map: {'role': role, 'active': true},
        );
        expect(profile.isAdmin, role == 'ADMIN');
        expect(profile.isFarmer, role == 'FERMIER');
        expect(profile.isVet, role == 'VETERINAIRE');
        expect(profile.isDepot, role == 'DEPOT');
        expect(profile.active, isTrue);
      }
    });

    test('Un profil absent ou inactif ne devient pas actif', () {
      for (final map in <Map<String, dynamic>>[
        {},
        {'role': 'ADMIN', 'active': false},
        {'role': 'ADMIN', 'active': 'true'},
      ]) {
        final profile = UserProfile.fromMap(
          uid: 'test-user',
          farmId: 'test-farm',
          map: map,
        );
        expect(profile.active, isFalse);
      }
    });
  });
}
