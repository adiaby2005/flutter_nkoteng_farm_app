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
  // NK02A : un compte Auth ne confère plus aucun droit métier.
  // Aucun profil ni invitation n'est créé, modifié ou consommé ici.
  // La future administration des comptes provisionnera explicitement les droits.
  console.log(`NK02A: compte Auth sans attribution automatique: ${user.uid}`);
  return null;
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

  if (!callerDoc.exists || !require('./access_guard').isAdmin(callerDoc.data(), context)) {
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
// NK02B.1 — administration des comptes par le serveur.
function accountHandlers() {
  return require('./account_admin')({
    db, auth: () => admin.auth(), HttpsError: functions.https.HttpsError,
    timestamp: () => admin.firestore.FieldValue.serverTimestamp(), farmId: FARM_ID,
  });
}
exports.nkCreateUser = functions.https.onCall((data, context) => accountHandlers().create(data, context));
exports.nkUpdateUser = functions.https.onCall((data, context) => accountHandlers().edit(data, context));
exports.nkSetUserActive = functions.https.onCall((data, context) => accountHandlers().setActive(data, context));
exports.nkDeleteUser = functions.https.onCall((data, context) => accountHandlers().remove(data, context));

function profileHandlers() {
  return require('./permission_profiles')({db, HttpsError: functions.https.HttpsError, timestamp: () => admin.firestore.FieldValue.serverTimestamp(), farmId:FARM_ID});
}
exports.nkListPermissionProfiles = functions.https.onCall((d,c)=>profileHandlers().list(d,c));
exports.nkSavePermissionProfile = functions.https.onCall((d,c)=>profileHandlers().save(d,c));
exports.nkAssignPermissionProfile = functions.https.onCall((d,c)=>profileHandlers().assign(d,c));
exports.nkCompletePasswordChange = functions.https.onCall((d,c)=>require('./password_change')({db,auth:()=>admin.auth(),HttpsError:functions.https.HttpsError,timestamp:()=>admin.firestore.FieldValue.serverTimestamp(),farmId:FARM_ID})(d,c));

// NK02B.3 — réinitialisation administrative sécurisée.
exports.nkResetUserPassword = functions.https.onCall((d,c)=>require('./password_reset')({db,auth:()=>admin.auth(),HttpsError:functions.https.HttpsError,timestamp:()=>admin.firestore.FieldValue.serverTimestamp(),farmId:FARM_ID})(d,c));

// NK03B / NK04 / NK05A — premières opérations métier côté serveur.
const buildingHandlers=()=>require('./building_subjects')({db,HttpsError:functions.https.HttpsError,timestamp:()=>admin.firestore.FieldValue.serverTimestamp(),farmId:FARM_ID});
exports.nkSaveBuilding=functions.https.onCall((d,c)=>buildingHandlers().saveBuilding(d,c));
exports.nkEnterSubjectLot=functions.https.onCall((d,c)=>buildingHandlers().entry(d,c));
exports.nkOutSubjects=functions.https.onCall((d,c)=>buildingHandlers().out(d,c));
exports.nkTransferSubjects=functions.https.onCall((d,c)=>buildingHandlers().transfer(d,c));
exports.nkAssignBusinessScopes=functions.https.onCall((d,c)=>buildingHandlers().assignScopes(d,c));

exports.nkEditActiveSubjectLot=functions.https.onCall((d,c)=>buildingHandlers().editLot(d,c));

// NK05B / NK06A / NK07A / NK08A — clôture, achats et rapport transactionnel.
const dailyHandlers=()=>require('./daily_business')({db,HttpsError:functions.https.HttpsError,timestamp:()=>admin.firestore.FieldValue.serverTimestamp(),farmId:FARM_ID});
exports.nkSaveDailyReport=functions.https.onCall((d,c)=>dailyHandlers().save(d,c));
exports.nkAddPurchase=functions.https.onCall((d,c)=>dailyHandlers().purchase(d,c));
exports.nkCloseSubjectLot=functions.https.onCall((d,c)=>buildingHandlers().closeLot(d,c));
exports.nkSaveItem=functions.https.onCall((d,c)=>dailyHandlers().saveItem(d,c));
exports.nkAdjustItemStock=functions.https.onCall((d,c)=>dailyHandlers().adjustItem(d,c));
