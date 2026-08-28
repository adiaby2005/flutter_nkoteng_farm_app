const functions = require('firebase-functions/v1');
const admin = require('firebase-admin');

admin.initializeApp();

const db = admin.firestore();
const FARM_ID = 'farm_nkoteng';

// ============================================
// 1. SYNCHRONISATION AUTOMATIQUE DES STOCKS
// ============================================
exports.syncFarmGlobalOnBuildingUpdate = functions.firestore
    .document('farms/{farmId}/stocks_eggs/{documentId}')
    .onWrite(async (change, context) => {
        const farmId = context.params.farmId;
        const documentId = context.params.documentId;

        // Ne traiter que les documents qui commencent par BUILDING_
        if (!documentId.startsWith('BUILDING_')) {
            return null;
        }

        console.log(`🔄 [${new Date().toISOString()}] Déclencheur: ${documentId} modifié`);

        // Petite pause pour laisser le temps à d'autres modifications d'arriver
        await new Promise(resolve => setTimeout(resolve, 2000));

        try {
            // Récupérer TOUS les documents BUILDING_
            const buildingsSnapshot = await admin.firestore()
                .collection('farms')
                .doc(farmId)
                .collection('stocks_eggs')
                .where(admin.firestore.FieldPath.documentId(), '>=', 'BUILDING_')
                .where(admin.firestore.FieldPath.documentId(), '<=', 'BUILDING_\uf8ff')
                .get();

            console.log(`📊 Bâtiments trouvés: ${buildingsSnapshot.size}`);

            // Initialiser les totaux
            const totalByGrade = {
                SMALL: 0,
                MEDIUM: 0,
                LARGE: 0,
                XL: 0
            };
            let totalBroken = 0;

            // Parcourir tous les bâtiments
            for (const doc of buildingsSnapshot.docs) {
                const data = doc.data();
                const eggsByGrade = data.eggsByGrade || {};

                totalByGrade.SMALL += eggsByGrade.SMALL || 0;
                totalByGrade.MEDIUM += eggsByGrade.MEDIUM || 0;
                totalByGrade.LARGE += eggsByGrade.LARGE || 0;
                totalByGrade.XL += eggsByGrade.XL || 0;
                totalBroken += data.brokenTotalEggs || 0;
            }

            // Calculer le total
            const totalGood = totalByGrade.SMALL + totalByGrade.MEDIUM +
                              totalByGrade.LARGE + totalByGrade.XL;

            console.log(`📊 Totaux calculés:`);
            console.log(`   - SMALL: ${totalByGrade.SMALL}`);
            console.log(`   - MEDIUM: ${totalByGrade.MEDIUM}`);
            console.log(`   - LARGE: ${totalByGrade.LARGE}`);
            console.log(`   - XL: ${totalByGrade.XL}`);
            console.log(`   - Total œufs: ${totalGood}`);
            console.log(`   - Total casses: ${totalBroken}`);

            // Mettre à jour FARM_GLOBAL
            const farmGlobalRef = admin.firestore()
                .collection('farms')
                .doc(farmId)
                .collection('stocks_eggs')
                .doc('FARM_GLOBAL');

            await farmGlobalRef.set({
                eggsByGrade: totalByGrade,
                goodTotalEggs: totalGood,
                brokenTotalEggs: totalBroken,
                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
                lastSync: admin.firestore.FieldValue.serverTimestamp(),
                source: 'cloud_function',
                buildingsCount: buildingsSnapshot.size
            }, { merge: true });

            console.log(`✅ FARM_GLOBAL synchronisé: ${totalGood} œufs, ${totalBroken} casses`);
            return null;

        } catch (error) {
            console.error(`❌ Erreur synchronisation stock:`, error);
            return null;
        }
    });

// ============================================
// 2. CRÉATION AUTOMATIQUE DE PROFIL UTILISATEUR
// ============================================
exports.createUserProfile = functions.auth.user().onCreate(async (user) => {
  console.log(`👤 Nouvel utilisateur créé: ${user.uid} - ${user.email}`);

  try {
    // Vérifier s'il existe une invitation pour cet email
    const invitesSnapshot = await db
      .collection('farms')
      .doc(FARM_ID)
      .collection('invites')
      .where('emailLower', '==', user.email?.toLowerCase())
      .where('used', '==', false)
      .limit(1)
      .get();

    let role = 'FERMIER'; // Rôle par défaut
    let displayName = user.displayName || '';
    let active = true;

    // Si une invitation existe, utiliser ses paramètres
    if (!invitesSnapshot.empty) {
      const inviteDoc = invitesSnapshot.docs[0];
      const inviteData = inviteDoc.data();

      role = inviteData.role || 'FERMIER';
      displayName = inviteData.displayName || displayName;
      active = inviteData.active !== false;

      console.log(`✅ Invitation trouvée: ${inviteDoc.id}, rôle: ${role}`);

      // Marquer l'invitation comme utilisée
      await inviteDoc.ref.update({
        used: true,
        usedAt: admin.firestore.FieldValue.serverTimestamp(),
        usedByUid: user.uid,
        usedByEmail: user.email
      });
    } else {
      console.log(`ℹ️ Aucune invitation pour ${user.email}, rôle par défaut: ${role}`);
    }

    // Créer le profil utilisateur
    const userProfile = {
      uid: user.uid,
      email: user.email,
      displayName: displayName,
      role: role,
      active: active,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      source: 'auth_onCreate',
      lastLogin: admin.firestore.FieldValue.serverTimestamp(),
    };

    // Ajouter la photo si disponible
    if (user.photoURL) {
      userProfile.photoURL = user.photoURL;
    }

    // Sauvegarder dans Firestore
    await db
      .collection('farms')
      .doc(FARM_ID)
      .collection('users')
      .doc(user.uid)
      .set(userProfile, { merge: true });

    console.log(`✅ Profil créé pour ${user.uid}`);
    return null;

  } catch (error) {
    console.error(`❌ Erreur création profil:`, error);
    return null;
  }
});

// ============================================
// 3. MISE À JOUR DU PROFIL - VERSION CORRIGÉE (SANS BOUCLE INFINIE)
// ============================================
exports.updateUserProfile = functions.firestore
  .document(`farms/{farmId}/users/{userId}`)
  .onUpdate(async (change, context) => {
    const before = change.before.data();
    const after = change.after.data();
    const userId = context.params.userId;

    console.log(`🔄 Mise à jour profil: ${userId}`);

    // ✅ ÉVITER LA BOUCLE INFINIE
    // Vérifier si la seule chose qui a changé est updatedAt
    const beforeUpdatedAt = before.updatedAt ? before.updatedAt.toMillis() : 0;
    const afterUpdatedAt = after.updatedAt ? after.updatedAt.toMillis() : 0;

    // Créer des copies sans updatedAt pour comparer
    const beforeWithoutTimestamp = { ...before };
    const afterWithoutTimestamp = { ...after };
    delete beforeWithoutTimestamp.updatedAt;
    delete afterWithoutTimestamp.updatedAt;

    // Si seulement updatedAt a changé, ne rien faire
    if (JSON.stringify(beforeWithoutTimestamp) === JSON.stringify(afterWithoutTimestamp)) {
      console.log('⏭️ Ignoré (seulement updatedAt)');
      return null;
    }

    // Journaliser les changements importants
    if (before.role !== after.role) {
      console.log(`📝 Rôle changé: ${before.role} -> ${after.role}`);
    }
    if (before.active !== after.active) {
      console.log(`📝 Statut actif: ${before.active} -> ${after.active}`);
    }

    // Mettre à jour le timestamp
    return change.after.ref.update({
      updatedAt: admin.firestore.FieldValue.serverTimestamp()
    });
  });

// ============================================
// 4. SUPPRESSION DE PROFIL
// ============================================
exports.deleteUserProfile = functions.auth.user().onDelete(async (user) => {
  console.log(`🗑️ Utilisateur supprimé: ${user.uid}`);

  try {
    // Option: Marquer comme inactif (plus sûr que la suppression)
    await db
      .collection('farms')
      .doc(FARM_ID)
      .collection('users')
      .doc(user.uid)
      .update({
        active: false,
        deletedAt: admin.firestore.FieldValue.serverTimestamp(),
        deletedBy: 'auth_onDelete'
      });

    console.log(`✅ Profil marqué inactif pour ${user.uid}`);
    return null;

  } catch (error) {
    console.error(`❌ Erreur suppression profil:`, error);
    return null;
  }
});

// ============================================
// 5. NETTOYAGE DES INVITATIONS EXPIRÉES
// ============================================
exports.cleanupExpiredInvites = functions.pubsub
  .schedule('every 24 hours')
  .onRun(async (context) => {
    console.log('🧹 Nettoyage des invitations expirées...');

    const thirtyDaysAgo = new Date();
    thirtyDaysAgo.setDate(thirtyDaysAgo.getDate() - 30);

    try {
      const expiredInvites = await db
        .collection('farms')
        .doc(FARM_ID)
        .collection('invites')
        .where('used', '==', false)
        .where('createdAt', '<', thirtyDaysAgo)
        .get();

      let count = 0;
      const batch = db.batch();

      expiredInvites.docs.forEach(doc => {
        batch.update(doc.ref, {
          active: false,
          expiredAt: admin.firestore.FieldValue.serverTimestamp(),
          expirationNote: 'Auto-cleanup after 30 days'
        });
        count++;
      });

      if (count > 0) {
        await batch.commit();
        console.log(`✅ ${count} invitations marquées comme expirées`);
      } else {
        console.log('✅ Aucune invitation expirée trouvée');
      }

    } catch (error) {
      console.error('❌ Erreur nettoyage invitations:', error);
    }

    return null;
  });

// ============================================
// 6. STATISTIQUES UTILISATEURS
// ============================================
exports.getUserStats = functions.https.onCall(async (data, context) => {
  // Vérifier que l'utilisateur est authentifié
  if (!context.auth) {
    throw new functions.https.HttpsError(
      'unauthenticated',
      'Vous devez être connecté'
    );
  }

  // Vérifier que c'est un admin
  const callerUid = context.auth.uid;
  const callerDoc = await db
    .collection('farms')
    .doc(FARM_ID)
    .collection('users')
    .doc(callerUid)
    .get();

  if (!callerDoc.exists || callerDoc.data()?.role !== 'ADMIN') {
    throw new functions.https.HttpsError(
      'permission-denied',
      'Accès réservé aux administrateurs'
    );
  }

  try {
    const usersSnapshot = await db
      .collection('farms')
      .doc(FARM_ID)
      .collection('users')
      .get();

    const stats = {
      total: usersSnapshot.size,
      byRole: {},
      active: 0,
      inactive: 0
    };

    usersSnapshot.docs.forEach(doc => {
      const data = doc.data();
      const role = data.role || 'FERMIER';

      stats.byRole[role] = (stats.byRole[role] || 0) + 1;

      if (data.active === true) {
        stats.active++;
      } else {
        stats.inactive++;
      }
    });

    return stats;

  } catch (error) {
    throw new functions.https.HttpsError('internal', error.message);
  }
});

// ============================================
// 7. VÉRIFICATION DE SANTÉ (Health Check)
// ============================================
exports.healthCheck = functions.https.onRequest(async (req, res) => {
  res.status(200).json({
    status: 'ok',
    timestamp: new Date().toISOString(),
    functions: [
      'syncFarmGlobalOnBuildingUpdate',
      'createUserProfile',
      'updateUserProfile',
      'deleteUserProfile',
      'cleanupExpiredInvites',
      'getUserStats',
      'healthCheck'
    ]
  });
});

console.log('✅ Toutes les Cloud Functions sont chargées');