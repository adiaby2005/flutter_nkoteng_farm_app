const functions = require('firebase-functions/v1');
const { initializeApp, getApps } = require('firebase-admin/app');
const { getFirestore, FieldValue, FieldPath } = require('firebase-admin/firestore');
const { getAuth } = require('firebase-admin/auth');

const app = initializeApp();
const db = getFirestore(app);
const sdk = { initializeApp, getApps, getFirestore, FieldValue, FieldPath };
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

        // La lecture du verrou et l'écriture de l'agrégat sont atomiques.
        return db.runTransaction(async tx => {
            const farm = db.collection('farms').doc(farmId);
            const marker = await tx.get(farm.collection('commercial_cutover').doc('current'));
            if (marker.exists) return null;
            const stocks = farm.collection('stocks_eggs');
            const docs = await tx.get(stocks.where(FieldPath.documentId(), '>=', 'BUILDING_').where(FieldPath.documentId(), '<=', 'BUILDING_\uf8ff'));
            const eggsByGrade = {SMALL:0,MEDIUM:0,LARGE:0,XL:0};
            let brokenTotalEggs = 0;
            for (const doc of docs.docs) {
                const d = doc.data();
                for (const g of Object.keys(eggsByGrade)) eggsByGrade[g] += d.eggsByGrade?.[g] || 0;
                brokenTotalEggs += d.brokenTotalEggs || 0;
            }
            tx.set(stocks.doc('FARM_GLOBAL'), {eggsByGrade,goodTotalEggs:Object.values(eggsByGrade).reduce((a,b)=>a+b,0),brokenTotalEggs,updatedAt:FieldValue.serverTimestamp(),lastSync:FieldValue.serverTimestamp(),source:'cloud_function',buildingsCount:docs.size},{merge:true});
            return null;
        });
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
      updatedAt: FieldValue.serverTimestamp()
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
        deletedAt: FieldValue.serverTimestamp(),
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
          expiredAt: FieldValue.serverTimestamp(),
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
    db, auth: () => getAuth(app), HttpsError: functions.https.HttpsError,
    timestamp: () => FieldValue.serverTimestamp(), farmId: FARM_ID,
  });
}
exports.nkCreateUser = functions.https.onCall((data, context) => accountHandlers().create(data, context));
exports.nkUpdateUser = functions.https.onCall((data, context) => accountHandlers().edit(data, context));
exports.nkSetUserActive = functions.https.onCall((data, context) => accountHandlers().setActive(data, context));
exports.nkDeleteUser = functions.https.onCall((data, context) => accountHandlers().remove(data, context));

function profileHandlers() {
  return require('./permission_profiles')({db, HttpsError: functions.https.HttpsError, timestamp: () => FieldValue.serverTimestamp(), farmId:FARM_ID});
}
exports.nkListPermissionProfiles = functions.https.onCall((d,c)=>profileHandlers().list(d,c));
exports.nkSavePermissionProfile = functions.https.onCall((d,c)=>profileHandlers().save(d,c));
exports.nkAssignPermissionProfile = functions.https.onCall((d,c)=>profileHandlers().assign(d,c));
exports.nkCompletePasswordChange = functions.https.onCall((d,c)=>require('./password_change')({db,auth:()=>getAuth(app),HttpsError:functions.https.HttpsError,timestamp:()=>FieldValue.serverTimestamp(),farmId:FARM_ID})(d,c));

// NK02B.3 — réinitialisation administrative sécurisée.
exports.nkResetUserPassword = functions.https.onCall((d,c)=>require('./password_reset')({db,auth:()=>getAuth(app),HttpsError:functions.https.HttpsError,timestamp:()=>FieldValue.serverTimestamp(),farmId:FARM_ID})(d,c));

// NK03B / NK04 / NK05A — premières opérations métier côté serveur.
const buildingHandlers=(guarded=true)=>require('./building_subjects')({db:guarded?trainingOptions().db:db,HttpsError:functions.https.HttpsError,timestamp:()=>FieldValue.serverTimestamp(),farmId:FARM_ID});
exports.nkSaveBuilding=functions.https.onCall((d,c)=>buildingHandlers().saveBuilding(d,c));
exports.nkEnterSubjectLot=functions.https.onCall((d,c)=>buildingHandlers().entry(d,c));
exports.nkOutSubjects=functions.https.onCall((d,c)=>buildingHandlers().out(d,c));
exports.nkTransferSubjects=functions.https.onCall((d,c)=>buildingHandlers().transfer(d,c));
exports.nkAssignBusinessScopes=functions.https.onCall((d,c)=>buildingHandlers(false).assignScopes(d,c));

exports.nkEditActiveSubjectLot=functions.https.onCall((d,c)=>buildingHandlers().editLot(d,c));

// NK05B / NK06A / NK07A / NK08A — clôture, achats et rapport transactionnel.
const dailyHandlers=()=>require('./daily_business')({db:trainingOptions().db,HttpsError:functions.https.HttpsError,timestamp:()=>FieldValue.serverTimestamp(),farmId:FARM_ID});
exports.nkSaveDailyReport=functions.https.onCall((d,c)=>dailyHandlers().save(d,c));
exports.nkAddPurchase=functions.https.onCall((d,c)=>dailyHandlers().purchase(d,c));
exports.nkCloseSubjectLot=functions.https.onCall((d,c)=>buildingHandlers().closeLot(d,c));
exports.nkSaveItem=functions.https.onCall((d,c)=>dailyHandlers().saveItem(d,c));
exports.nkAdjustItemStock=functions.https.onCall((d,c)=>dailyHandlers().adjustItem(d,c));

// NK09C.1 : diagnostic historique seulement. Aucun endpoint d'écriture activé.
exports.nkCommercialPreflight=functions.https.onCall((d,c)=>require('./commercial_preflight')({db,HttpsError:functions.https.HttpsError,timestamp:()=>FieldValue.serverTimestamp(),farmId:FARM_ID,documentId:()=>FieldPath.documentId()})(d,c));

// NK08C.1 — Référentiel de zones logiques. Aucun mouvement de stock.
const farmLayoutHandlers=(guarded=false)=>require('./farm_layout')({db:guarded?trainingOptions().db:db,HttpsError:functions.https.HttpsError,timestamp:()=>FieldValue.serverTimestamp(),farmId:FARM_ID,documentId:()=>FieldPath.documentId()});
exports.nkFarmLayoutState=functions.https.onCall((d,c)=>farmLayoutHandlers().state(d,c));
exports.nkSaveFarmLayout=functions.https.onCall((d,c)=>farmLayoutHandlers(true).save(d,c));

// NK09C.2C.1 — ouverture seule. Aucun circuit d'exploitation activé.
function cutoverOptions(){return {db,HttpsError:functions.https.HttpsError,timestamp:()=>FieldValue.serverTimestamp(),farmId:FARM_ID,documentId:()=>FieldPath.documentId()};}
function trainingOptions(){const opts=cutoverOptions();return {...opts,db:require('./cutover_control').trainingDb(opts)};}
const cutoverHandlers=()=>require('./cutover_control').create({...cutoverOptions(),enableTransitions:true,requireFinalChecks:true,requireTreasuryOpening:true,requireTreasuryObligations:true});
exports.nkCutoverState=functions.https.onCall((d,c)=>cutoverHandlers().state(d,c));
exports.nkFreezeFarmForOpening=functions.https.onCall((d,c)=>cutoverHandlers().freeze(d,c));
exports.nkActivateFarm=functions.https.onCall((d,c)=>cutoverHandlers().activate(d,c));
exports.nkTrainingBuildingsState=functions.https.onCall((d,c)=>require('./training_building_archive')(cutoverOptions()).state(d,c));
exports.nkArchiveTrainingBuilding=functions.https.onCall((d,c)=>require('./training_building_archive')(cutoverOptions()).archive(d,c));
exports.nkCentralEggStockState=functions.https.onCall((d,c)=>require('./central_egg_stock')(cutoverOptions()).state(d,c));
exports.nkSaveCentralEggInventory=functions.https.onCall((d,c)=>{
 if(d?.mode!=='OPENING')throw new functions.https.HttpsError('failed-precondition','Seule l’ouverture est autorisée durant la mise en service.');
 const opts=cutoverOptions();return require('./central_egg_stock')({...opts,db:require('./cutover_control').openingDb(opts,d.date)}).save(d,c);
});
exports.nkFarmRealOpeningState=functions.https.onCall((d,c)=>require('./farm_real_opening_api')(cutoverOptions()).nkFarmRealOpeningState(d,c));
exports.nkSaveFarmRealOpening=functions.https.onCall((d,c)=>require('./farm_real_opening_api')(cutoverOptions()).nkSaveFarmRealOpening(d,c));
exports.nkDepotOpeningState=functions.https.onCall((d,c)=>require('./depot_opening_api')(cutoverOptions()).nkDepotOpeningState(d,c));
exports.nkReconcileDepotOpening=functions.https.onCall((d,c)=>require('./depot_opening_api')(cutoverOptions()).nkReconcileDepotOpening(d,c));

// NK09C.2C.2 — routes réelles protégées ; aucun changement de phase déployable sans autorisation distincte.
const liveCall=(name)=>(d,c)=>require('./live_operations').invoke({...cutoverOptions(),integratedTreasury:true},name,d,c);
exports.nkCommercialListDepots=functions.https.onCall(liveCall('nkCommercialListDepots'));
exports.nkCommercialState=functions.https.onCall(liveCall('nkCommercialState'));
exports.nkCommercialList=functions.https.onCall(liveCall('nkCommercialList'));
exports.nkGetWholesaleTariff=functions.https.onCall(liveCall('nkGetWholesaleTariff'));
exports.nkSaveWholesaleTariff=functions.https.onCall(liveCall('nkSaveWholesaleTariff'));
exports.nkSaveRetailTariff=functions.https.onCall(liveCall('nkSaveRetailTariff'));
exports.nkDispatchWholesale=functions.https.onCall(liveCall('nkDispatchWholesale'));
exports.nkReceiveWholesale=functions.https.onCall(liveCall('nkReceiveWholesale'));
exports.nkPayWholesale=functions.https.onCall(liveCall('nkPayWholesale'));
exports.nkSaveRetailCustomer=functions.https.onCall(liveCall('nkSaveRetailCustomer'));
exports.nkSellRetail=functions.https.onCall(liveCall('nkSellRetail'));
exports.nkRecoverRetail=functions.https.onCall(liveCall('nkRecoverRetail'));
exports.nkAdjustDepotInventory=functions.https.onCall(liveCall('nkAdjustDepotInventory'));
exports.nkDailyWorkspaceState=functions.https.onCall(liveCall('nkDailyWorkspaceState'));
exports.nkSaveZoneDailyReport=functions.https.onCall(liveCall('nkSaveZoneDailyReport'));
exports.nkSaveDailyDeclaration=functions.https.onCall(liveCall('nkSaveDailyDeclaration'));
exports.nkCountCentralEggStock=functions.https.onCall(liveCall('nkCountCentralEggStock'));
exports.nkRecordCentralEggLoss=functions.https.onCall(liveCall('nkRecordCentralEggLoss'));
exports.nkRealAddPurchase=functions.https.onCall(liveCall('nkRealAddPurchase'));
exports.nkRealSaveItem=functions.https.onCall(liveCall('nkRealSaveItem'));
exports.nkRealAdjustItemStock=functions.https.onCall(liveCall('nkRealAdjustItemStock'));
exports.nkRealInputsState=functions.https.onCall(liveCall('nkRealInputsState'));

// NK09C.2C.3A — routes réelles volailles, sans autoriser la bascule.
const realSubjectHandlers=()=>require('./real_subjects')(cutoverOptions());
exports.nkRealSubjectsState=functions.https.onCall((d,c)=>realSubjectHandlers().state(d,c));
exports.nkRealSaveSubjectOperation=functions.https.onCall((d,c)=>realSubjectHandlers().save(d,c));

exports.nkRealSubjectHistory=functions.https.onCall((d,c)=>realSubjectHandlers().history(d,c));

// NK11B — trésorerie administrateur, validation serveur uniquement.
const treasuryHandlers=()=>require('./treasury_workspace')(cutoverOptions());
exports.nkTreasuryState=functions.https.onCall((d,c)=>treasuryHandlers().state(d,c));
exports.nkOpenTreasury=functions.https.onCall((d,c)=>treasuryHandlers().open(d,c));
exports.nkPostTreasury=functions.https.onCall((d,c)=>treasuryHandlers().post(d,c));

// NK11B3: server-only financial extensions; deploy together after recipe.
exports.nkOpenTreasuryObligations=functions.https.onCall((d,c)=>require('./treasury_extensions')(cutoverOptions()).open(d,c));
exports.nkPostTreasuryExtension=functions.https.onCall((d,c)=>require('./treasury_extensions')(cutoverOptions()).post(d,c));
exports.nkTreasuryPage=functions.https.onCall((d,c)=>require('./treasury_pages')(cutoverOptions()).page(d,c));

// NK12B3D2 : lecture administrative seulement ; aucune tâche d'écriture activée.
exports.nkSheetsSyncPage=functions.https.onCall((d,c)=>require('./sheets_supervision')(cutoverOptions()).page(d,c));

// NK12B3D2B2 : diagnostic planifié de la copie, sans aucun accès Firestore ou écriture Sheets.
// La variable NK_SHEETS_PROBE_ENABLED doit être explicitement configurée pour autoriser les lectures.
exports.nkSheetsScheduledProbe=require('./sheets_technical_probe').scheduled(functions);

// NK12B3D2B3B2 : recette du jeton éditeur, transport Sheets GET uniquement.
exports.nkSheetsScheduledWriterProbe=require('./sheets_writer_probe').scheduled(functions);

// NK12B3D2B3C1 : one manually approved synthetic receipt; private IAM HTTP only.
exports.nkSheetsManualWriterTrial=require('./sheets_writer_trial').manual(functions);

// Scheduled synthetic receipt trial: disabled by default; separate Firestore project only.
exports.nkSheetsScheduledReceiptTrial=require('./sheets_scheduled_receipt_trial').scheduled(functions,sdk);

// NK12 final: historical archive and real-period analytics; no automatic business writes to Sheets.
const archiveHandlers=()=>require('./historical_import_gateway')(cutoverOptions());
exports.nkHistoricalArchiveState=functions.https.onCall((d,c)=>archiveHandlers().state(d,c));
exports.nkHistoricalArchivePage=functions.https.onCall((d,c)=>archiveHandlers().page(d,c));
exports.nkHistoricalArchiveStart=functions.https.onCall((d,c)=>archiveHandlers().start(d,c));
exports.nkHistoricalArchiveBatch=functions.https.onCall((d,c)=>archiveHandlers().batch(d,c));
exports.nkPeriodReport=functions.https.onCall((d,c)=>require('./nk12_reporting')(cutoverOptions()).report(d,c));
exports.nkSheetsInspectSource=functions.https.onCall((d,c)=>require('./nk12_source_diagnostic')(cutoverOptions()).inspect(d,c));

exports.nkSheetsPreflightCopy=require('./nk14h_preflight_copy').manual(functions);

exports.nkSheetsDailyCopyPilot=require('./nk14h_pilot_daily').manual(functions);

exports.nkSheetsFullDailyCopyPilot=require('./nk14h_full_daily').manual(functions);

exports.nkSheetsLiveSourcePreview=require('./nk14h_live_sources').manual(functions,cutoverOptions);
