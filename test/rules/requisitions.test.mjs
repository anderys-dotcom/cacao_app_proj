// Run with firebase emulators:exec --only auth,firestore --project demo-cacao-req "node --test test/rules/requisitions.test.mjs".
import { before, test } from 'node:test';
import assert from 'node:assert/strict';
import {randomInt} from 'node:crypto';

const project = 'demo-cacao-req';
const db = 'http://127.0.0.1:8080/v1/projects/' + project + '/databases/(default)/documents';
const auth = 'http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:';
const root = 'projects/' + project + '/databases/(default)/documents/';
const ts = { timestampValue: '2026-12-09T10:00:00Z' };
const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const code = Array.from({length: 8}, () => alphabet[randomInt(alphabet.length)]).join('');
const id = 'REQ-' + code + '-20261209-0001';
const req = 'requisitions/' + id;
let buyer, admin, manager;

function value(v) {
  if (v === null) return { nullValue: null };
  if (Array.isArray(v)) return { arrayValue: { values: v.map(value) } };
  if (typeof v === 'string') return { stringValue: v };
  if (typeof v === 'number') return { integerValue: String(v) };
  if (typeof v === 'boolean') return { booleanValue: v };
  if (typeof v === 'object' && !Object.keys(v).some(k => k.endsWith('Value'))) {
    return {mapValue:{fields:Object.fromEntries(Object.entries(v).map(([k,v]) => [k,value(v)]))}};
  }
  return v;
}
function write(path, fields, mask) {
  const update = { name: root + path, fields: Object.fromEntries(Object.entries(fields).map(([k,v]) => [k,value(v)])) };
  return mask ? { update, updateMask: { fieldPaths: Object.keys(fields) } } : { update };
}
function commit(token, ...writes) {
  return fetch(db + ':commit', { method:'POST', headers: { 'Content-Type':'application/json',
    ...(token ? {Authorization:'Bearer ' + token} : {}) }, body: JSON.stringify({writes}) });
}
async function check(response, status = 200) {
  const result = await response;
  const message = await result.text();
  assert.equal(result.status, status, message);
}
async function account(role) {
  const email = role + '-' + code + '@example.test';
  const account = await fetch(auth + 'signUp?key=demo', { method:'POST',
    headers:{'Content-Type':'application/json'}, body:JSON.stringify({email,password:'emulator-only-123',returnSecureToken:true}) });
  assert.equal(account.status,200);
  const {idToken,localId} = await account.json();
  await check(commit('owner',write('users/' + localId,{name: role, username:role,email,role,createdAt:ts})));
  return {token:idToken, uid:localId};
}
function header() {
  return {requisitionNo:id,triggerType:'urgent_request',preparedBy:buyer.uid,preparedByName:'procurement_officer',
    status:'draft',notes:'',createdAt:ts,itemIds:['line'],revision:1};
}
const line = {itemId:'beans', itemName:'Beans',quantityRequested:10,estimatedUnitPrice:20};
function log(action, revision) {
  return write('activityLogs/' + id + '_' + action + '_' + revision, {action,entityType:'requisition',entityId:id,
    userId:buyer.uid,description:action,oldValues:null,newValues:null,createdAt:ts});
}
before(async () => {
  buyer = await account('procurement_officer');
  admin = await account('admin');
  manager = await account('manager');
  await check(commit('owner',write('deviceCodes/' + code,{registeredBy:buyer.uid,createdAt:ts})));

});

test('lean alerts validate demand and link one officer-created draft', async () => {
  const month = '2099-11';
  const forecast = 'forecasts/' + month;
  const alert = 'stockpileAlerts/' + month;
  const draftId = id.replace(/0001$/, '0401');
  const draft = 'requisitions/' + draftId;
  const plan = (demand, season = 'lean') =>
    write(forecast, {expectedDemandG:demand,seasonType:season}, true);
  const serverTime = (operation, field) => ({
    ...operation, updateTransforms:[{fieldPath:field,setToServerValue:'REQUEST_TIME'}],
  });
  const newAlert = shortfall => serverTime(write(alert,{
    status:'active',message:'Lean-season supply shortfall for ' + month,shortfallG:shortfall,
  }), 'createdAt');
  await check(commit('owner',write(forecast,{
    calculatedSupplyG:8000,predictedSupplyG:8000,source:'calculated',generatedAt:ts,
  })));
  await check(commit(buyer.token,plan(10000)),403);
  await check(commit(admin.token,plan(0)),403);
  await check(commit(admin.token,plan(10000,'normal')));
  await check(commit(buyer.token,newAlert(2000)),403);
  await check(commit(admin.token,plan(10000)));
  await check(commit(buyer.token,newAlert(1999)),403);
  await check(commit(buyer.token,newAlert(2000)));
  await check(commit(buyer.token,newAlert(2000)),403);
  await check(fetch(db+'/'+alert),403);
  await check(fetch(db+'/'+draft,{headers:{Authorization:'Bearer '+buyer.token}}),404);
  await check(commit(buyer.token,write(alert,{requisitionId:draftId},true)),403);

  const newDraft = write(draft,{...header(),requisitionNo:draftId,
    triggerType:'lean_season_stockpile',triggerSourceId:month});
  const audit = write('activityLogs/'+draftId+'_create_1',{
    action:'create',entityType:'requisition',entityId:draftId,userId:buyer.uid,
    description:'Created draft',createdAt:ts,oldValues:null,newValues:null,
  });
  await check(commit(buyer.token,newDraft,audit),403);
  await check(commit(buyer.token,newDraft,audit,write(alert,{requisitionId:draftId},true)));
  await check(commit(buyer.token,write(draft,{triggerType:'urgent_request',revision:2},true)),403);
  await check(commit(buyer.token,serverTime(write(alert,{
    status:'resolved',resolvedBy:buyer.uid,
  },true),'resolvedAt')),403);
  await check(commit(buyer.token,serverTime(write(alert,{
    status:'acknowledged',acknowledgedBy:buyer.uid,
  },true),'acknowledgedAt')));
  await check(commit(manager.token,serverTime(write(alert,{
    status:'resolved',resolvedBy:manager.uid,
  },true),'resolvedAt')));
});

test('weekly reminders use the current Manila week and can link one draft', async () => {
  const hour = 3600000;
  const weekLength = 7 * 24 * hour;
  const now = Date.now();
  const manila = new Date(now + 8 * hour);
  const start = Date.UTC(manila.getUTCFullYear(),manila.getUTCMonth(),manila.getUTCDate())
    - ((manila.getUTCDay()+6)%7)*24*hour - 8*hour;
  const weekId = 'week-'+start;
  const path = 'weeklyPurchaseReminders/'+weekId;
  const create = (id, time) => ({
    ...write('weeklyPurchaseReminders/'+id,{weekStart:{timestampValue:new Date(time).toISOString()}}),
    updateTransforms:[{fieldPath:'createdAt',setToServerValue:'REQUEST_TIME'}],
  });
  await check(commit(buyer.token,create('week-'+(start+weekLength),start+weekLength)),403);
  await check(commit(buyer.token,create('week-'+(start-weekLength),start-weekLength)),403);
  await check(commit(buyer.token,create('incorrect-id',start)),403);
  if (now < start + 9*hour) {
    await check(commit(buyer.token,create(weekId,start)),403);
    return;
  }
  await check(commit(buyer.token,create(weekId,start)));
  await check(commit(buyer.token,create(weekId,start)),403);

  const draftId = id.replace(/0001$/, '0402');
  const draft = 'requisitions/'+draftId;
  const link = write(path,{requisitionId:draftId},true);
  const newDraft = write(draft,{...header(),requisitionNo:draftId,
    triggerType:'weekly_schedule',triggerSourceId:weekId});
  const audit = write('activityLogs/'+draftId+'_create_1',{
    action:'create',entityType:'requisition',entityId:draftId,userId:buyer.uid,
    description:'Created weekly draft',createdAt:ts,oldValues:null,newValues:null,
  });
  await check(commit(buyer.token,link),403);
  await check(commit(buyer.token,newDraft,audit),403);
  await check(commit(buyer.token,newDraft,audit,link));
  await check(commit(buyer.token,write(path,{requisitionId:id},true)),403);
});

test('wet pickup links the purchase, validates pod math and grade, and writes the supplier and audit atomically', async () => {
  const rid = id+'-wet-pickup';
  const reqPath = 'requisitions/'+rid;
  const assignment = reqPath+'/assignments/before-receipt';
  const receipted = reqPath+'/assignments/receipted';
  const dry = reqPath+'/assignments/dry';
  const seller = {supplierId:'farmer-'+code,supplierName:'Maya Test Farm'};
  const supplier = 'suppliers/'+seller.supplierId;
  const wet = {itemId:'wet_cacao_beans_purchase',itemName:'Wet cacao beans',kind:'wetBeans',pricingUnit:'kg'};
  const assigned = {...seller,consolidatorId:'buyer',consolidatorName:'Buyer',assignedAt:ts,
    status:'issued',receiptIds:[],amountIssued:200000,acknowledgmentReceiptNo:'ACK-WET'};
  const receiptPath = receipted+'/receipts/wet';
  await check(commit('owner',
    write(reqPath,{...header(),requisitionNo:rid,status:'purchased',itemIds:['line'],
      assignmentIds:['before-receipt','receipted','dry']}),
    write(reqPath+'/items/line',{...wet,quantityRequested:5000,estimatedUnitPrice:20000}),
    write(supplier,{name:seller.supplierName,isRegular:true}),
    write(assignment,assigned),
    write(receipted,{...assigned,receiptIds:['wet']}),
    write(dry,{...assigned,dryLineId:'dry',dryItemId:'beans'}),
    write(receiptPath,{...wet,quantity:5000,unitPrice:20000,receiptNo:'OR-WET-QA'}),
    write('settings/grade_a_max_defect',{value:{doubleValue:0.04}}),
    write('settings/grade_b_max_defect',{value:{doubleValue:0.09}}),
    write('settings/grade_c_max_defect',{value:{doubleValue:0.14}}),
  ));
  const first = {
    ...seller,requisitionId:rid,consolidatorName:'Buyer',stage:'pickup',beanType:'wet',
    inspectedBy:buyer.uid,inspectedAt:ts,wetLineId:'line',receiptPath:null,
    goodPodWeightG:30000,defectivePodWeightG:2000,hiddenDefectWeightG:1000,
    extractedBeanWeightG:8000,totalWeightG:32000,defectiveWeightG:3000,
    defectRateBps:937,grade:'C',
  };
  const firstId = code+'-wet-qa';
  const firstPath = 'inspections/'+firstId;
  function save(inspectionId, path, {patch = {}, second = false} = {}) {
    const data = {...first,assignmentId:path.split('/').at(-1),...patch};
    if (second) delete data.wetLineId;
    const auditFields = ['requisitionId','assignmentId','supplierId','totalWeightG','defectiveWeightG',
      'grade','defectRateBps','goodPodWeightG','defectivePodWeightG','hiddenDefectWeightG','extractedBeanWeightG'];
    return [
      write('inspections/'+inspectionId,data),
      write(path,{wetPickupInspectionId:inspectionId},true),
      write(supplier,{lastQualityWriteId:inspectionId,currentGrade:second ? 'B' : 'C',
        defectRateBps:second ? 535 : 937,defectSampleCount:second ? 2 : 1,lastInspectionAt:ts},true),
      write('activityLogs/pickup_'+inspectionId,{userId:buyer.uid,entityId:inspectionId,
        entityType:'Inspection',action:'create',description:'Recorded wet-bean pickup QA',createdAt:ts,
        newValues:Object.fromEntries(auditFields.map(key=>[key,data[key]]))}),
    ];
  }
  const firstWrites = save(firstId,assignment);
  function payment(grams, receiptId = 'wet-'+firstId) {
    const total = grams * 20;
    return [
      write(assignment,{receiptIds:[receiptId],receiptTotalCentavos:total},true),
      write(assignment+'/receipts/'+receiptId,{...wet,quantity:grams,unitPrice:20000,
        receiptNo:'OR-WET-PAY',pickupInspectionId:firstId}),
      assignmentLog(rid,'before-receipt',buyer,'record_receipts','receipts_1',
        {receiptNo:'OR-WET-PAY',lineCount:1,receiptTotalCentavos:total}),
    ];
  }
  await check(commit(buyer.token,...payment(8000)),403);
  for (const missing of firstWrites.keys()) {
    await check(commit(buyer.token,...firstWrites.filter((_,index)=>index !== missing)),403);
  }
  await check(commit(buyer.token,...save(firstId,dry)),403);
  for (const patch of [
    {hiddenDefectWeightG:30001}, {hiddenDefectWeightG:-1}, {goodPodWeightG:-1},
    {defectivePodWeightG:-1}, {extractedBeanWeightG:0}, {extractedBeanWeightG:29001},
    {totalWeightG:33000}, {defectiveWeightG:2000}, {defectRateBps:938}, {grade:'B'},
    {wetLineId:'other'}, {supplierId:'walkin'}, {consolidatorName:'Other'},
    {inspectedBy:manager.uid}, {receiptId:'wet',receiptPath},
  ]) {
    await check(commit(buyer.token,...save(firstId,assignment,{patch})),403);
  }
  await check(commit(buyer.token,...firstWrites));
  await check(commit(buyer.token,...payment(8001)),403);
  await check(commit(buyer.token,...payment(8000,'another-receipt')),403);
  await check(commit(buyer.token,...payment(8000)));
  await check(commit(buyer.token,...payment(8000)),403);
  function evidence(kind, fields, evidenceId = kind) {
    const operation = write(assignment+'/purchaseEvidence/'+evidenceId,
      {kind,recordedBy:buyer.uid,dataBase64:'/9j/2Q==',...fields});
    operation.updateTransforms = [{fieldPath:'recordedAt',setToServerValue:'REQUEST_TIME'}];
    return operation;
  }
  await check(commit(buyer.token,evidence('wetSupplierConfirmation',{signer:'Maya',inspectionId:'foreign'})),403);
  await check(commit(buyer.token,evidence('supplierAcknowledgment',{signer:' '})),403);
  await check(commit(buyer.token,evidence('cashRelease',{signer:'Cashier',dataBase64:'QUJDRA=='})),403);
  await check(commit(buyer.token,evidence('receipt',{receiptId:'other'},'receipt-other')),403);
  for (const operation of [
    evidence('wetSupplierConfirmation',{signer:'Maya',inspectionId:firstId}),
    evidence('supplierAcknowledgment',{signer:'Maya'}),
    evidence('cashRelease',{signer:'Cashier'}),
    evidence('receipt',{receiptId:'wet-'+firstId},'receipt-wet-'+firstId),
  ]) {
    await check(commit(buyer.token,operation));
    await check(commit(buyer.token,operation),403);
  }
  await check(fetch(db+'/'+assignment+'/purchaseEvidence/wetSupplierConfirmation'),403);
  function notification(kind, fields = {}) {
    const data = {recordedBy:buyer.uid,supplierId:seller.supplierId,notifiedName:'Maya',method:'call',...fields};
    const entry = write(assignment+'/supplierNotices/'+kind,data);
    entry.updateTransforms = [{fieldPath:'recordedAt',setToServerValue:'REQUEST_TIME'}];
    const audit = write('activityLogs/supplier-notice_'+rid+'_before-receipt_'+kind,{
      userId:buyer.uid,action:'record_supplier_notice',entityType:'supplierNotice',
      entityId:'before-receipt',description:'Recorded a manual call',createdAt:ts,
      newValues:{requisitionId:rid,kind,supplierId:data.supplierId,notifiedName:data.notifiedName,method:data.method},
    });
    return [entry,audit];
  }
  const cashNotice = notification('cashAdvance');
  await check(commit(buyer.token,cashNotice[0]),403);
  await check(commit(buyer.token,cashNotice[1]),403);
  await check(commit(buyer.token,...notification('cashAdvance',{method:'automatic'})),403);
  await check(commit(buyer.token,...notification('cashAdvance',{notifiedName:' '})),403);
  await check(commit(buyer.token,...cashNotice));
  await check(commit(buyer.token,...cashNotice),403);
  await check(commit(buyer.token,...notification('wetPickupCopy')));
  await check(commit(buyer.token,...save(code+'-wet-duplicate',assignment)),403);
  await check(commit(buyer.token,write(firstPath,{extractedBeanWeightG:9000},true)),403);
  await check(commit('owner', ...['a','b','c'].map(grade => ({
    delete: root+'settings/grade_'+grade+'_max_defect',
  }))));
  const secondId = code+'-wet-receipt-qa';
  const second = {second:true,patch:{receiptId:'wet',receiptPath,
    goodPodWeightG:24000,defectivePodWeightG:0,hiddenDefectWeightG:0,extractedBeanWeightG:6000,
    totalWeightG:24000,defectiveWeightG:0,defectRateBps:0,grade:'A'}};
  await check(commit(buyer.token,...save(secondId,receipted,{...second,
    patch:{...second.patch,receiptPath:assignment+'/receipts/wet'}})),403);
  await check(commit(buyer.token,...save(secondId,receipted,second)));
  const headers = {Authorization:'Bearer '+buyer.token};
  for (const doc of [firstPath,'inspections/'+secondId,'activityLogs/pickup_'+secondId,receiptPath]) {
    await check(fetch(db+'/'+doc,{headers}));
  }
  await check(fetch(db+'/'+firstPath),403);
});
test('admin manages assignment names and staff can read them', async () => {
  const consolidator = 'consolidators/' + code + '-directory';
  const cashier = 'cashiers/' + code + '-directory';
  await check(commit(buyer.token, write(consolidator, {name:'Buyer',isActive:true})), 403);
  await check(commit(buyer.token, write(cashier, {name:'Cashier',isActive:true})), 403);
  await check(commit(admin.token, write(consolidator, {name:'Consolidator',isActive:true,phone:null})));
  await check(commit(admin.token, write(cashier, {name:'Cashier',isActive:true})));
  await check(fetch(db+'/'+consolidator,{headers:{Authorization:'Bearer '+buyer.token}}));
  await check(fetch(db+'/'+cashier,{headers:{Authorization:'Bearer '+buyer.token}}));
  await check(commit(admin.token, write(cashier, {isActive:false}, true)));
  await check(commit(buyer.token, write(cashier, {isActive:true}, true)), 403);
  await check(commit(admin.token, write(cashier, {name:'  '}, true)), 403);
  await check(fetch(db+'/'+cashier), 403);
});
test('wet receipts create linked batches and allow excess or closing a short delivery', async () => {
  const rid = id + '-wet';
  const path = 'requisitions/' + rid;
  const assignment = path + '/assignments/wet-a';
  const receipt = assignment + '/receipts/wet-r';
  await check(commit('owner',
    write(path, {...header(), requisitionNo:rid, status:'purchased', revision:5}),
    write(assignment, {consolidatorId:'c1',consolidatorName:'Buyer',supplierId:'walkin',supplierName:'Walk-in market',assignedAt:ts,status:'issued',receiptIds:['wet-r']}),
    write(receipt, {receiptNo:'OR-WET',itemId:'wet_cacao_beans_purchase',itemName:'Wet cacao beans',quantity:5000,unitPrice:10000,pricingUnit:'kg',kind:'wetBeans'})));
  const arrival = (deliveryId, amount, oldTotal) => {
    const expected = 5000 - oldTotal;
    const variance = amount - expected;
    const classification = variance < 0 ? 'shortage' : variance <= 1 ? 'match' : 'excess';
    return [
      write(receipt+'/receivings/'+deliveryId, {
        quantity:amount,recordedBy:admin.uid,receivedAt:ts,note:'Wet arrival',
        fermentationBatchId:deliveryId,beanType:'wet',supplierId:'walkin',
        purchaseWeightG:expected,varianceG:variance,varianceType:classification,
        discrepancyStatus:classification === 'match' ? 'none' : 'open',
        ...(classification === 'match' ? {} : {discrepancyNote:'Wet arrival'}),
      }),
      write(receipt,{receivedQuantity:oldTotal+amount,lastReceivingId:deliveryId},true),
      write('fermentationBatches/'+deliveryId, {userId:admin.uid,wetWeightG:amount,startedAt:ts,durationHours:144,endsAt:ts,
        status:'fermenting',batchCode:'FB-261209-A1',supplier:'Walk-in market',purchaseRef:'OR-WET',boxNumber:'Box 1',receiptPath:receipt,
        purchaseWeightG:expected,varianceG:variance,finalWeightG:null,completedAt:null,stockMovementId:null}),
    ];
  };
  const mismatched = arrival('wet-bad-'+code,2000,0);
  mismatched[2].update.fields.wetWeightG = value(1000);
  await check(commit(admin.token,...mismatched),403);
  const first = 'wet-1-'+code;
  const shortage = arrival(first,2000,0);
  const forged = structuredClone(shortage);
  forged[0].update.fields.varianceG = value(0);
  await check(commit(admin.token,...forged),403);
  await check(commit(admin.token,...shortage));
  await check(commit(admin.token,...shortage),403);
  const variancePath = receipt+'/receivings/'+first;
  await check(commit(admin.token,write(variancePath,{varianceG:0},true)),403);
  const resolve = write(variancePath,{discrepancyStatus:'resolved',resolvedBy:admin.uid},true);
  resolve.updateTransforms = [{fieldPath:'resolvedAt',setToServerValue:'REQUEST_TIME'}];
  await check(commit(admin.token,resolve));
  await check(commit(admin.token,resolve),403);
  await check(commit(admin.token,...arrival('wet-2-'+code,3500,2000)));
  await check(commit(admin.token,...arrival('wet-3-'+code,100,5500)),403);
  const shortReceipt = assignment+'/receipts/wet-short';
  await check(commit('owner',write(shortReceipt,{receiptNo:'OR-SHORT',itemId:'wet_cacao_beans_purchase',itemName:'Wet cacao beans',quantity:3000,unitPrice:10000,pricingUnit:'kg',kind:'wetBeans',receivedQuantity:1000,lastReceivingId:'existing'})));
  await check(commit(admin.token,write(shortReceipt,{deliveryClosed:true,deliveryCloseNote:'Supplier sent less',deliveryClosedBy:admin.uid,deliveryClosedAt:ts},true)));
  await check(commit(admin.token,write(shortReceipt,{receivedQuantity:2000,lastReceivingId:'late'},true)),403);
});
test('only an officer can create an attributed draft and its audit entry together', async () => {
  const creation = [write(req,header()),write(req+'/items/line',line),log('create',1)];
  await check(commit(null,...creation),403);
  await check(commit(admin.token,...creation),403);
  await check(commit(buyer.token,creation[0]),403);
  await check(commit(buyer.token,...creation));
  await check(fetch(db+'/'+req,{headers:{Authorization:'Bearer '+admin.token}}));
  await check(fetch(db+'/activityLogs/'+id+'_create_1',{headers:{Authorization:'Bearer '+admin.token}}));
  await check(fetch(db+'/activityLogs/'+id+'_create_1'),403);
  const activityQuery = await fetch(db+':runQuery', {
    method:'POST', headers:{'Content-Type':'application/json',Authorization:'Bearer '+admin.token},
    body:JSON.stringify({structuredQuery:{from:[{collectionId:'activityLogs'}],
      where:{compositeFilter:{op:'AND',filters:[
        {fieldFilter:{field:{fieldPath:'entityType'},op:'EQUAL',value:{stringValue:'requisition'}}},
        {fieldFilter:{field:{fieldPath:'entityId'},op:'EQUAL',value:{stringValue:id}}},
      ]}},orderBy:[{field:{fieldPath:'createdAt'},direction:'DESCENDING'}]}}),
  });
  await check(activityQuery);
  await check(fetch(db+'/'+req),403);
});
test('draft edits are atomic and stale versions and invalid status changes are rejected',async () => {
  await check(commit(buyer.token,write(req+'/items/line',{quantityRequested:12},true)),403);
  await check(commit(buyer.token,write(req,{status:'approved',revision:2},true)),403);
  await check(commit(buyer.token,write(req,{revision:2,notes:'edited'},true),
    write(req+'/items/line',{quantityRequested:12},true)));
  await check(commit(buyer.token,write(req,{revision:2,notes:'stale'},true)),403);
  await check(commit(buyer.token,write(req,{revision:3,preparedBy:admin.uid},true)),403);
});
test('submission requires its audit entry and locks the header and lines',async () => {
  const submit = write(req,{status:'submitted',revision:3},true);
  await check(commit(buyer.token,submit),403);
  await check(commit(buyer.token,submit,log('submit',3)));
  await check(commit(buyer.token,write(req,{notes:'after submit',revision:4},true)),403);
  await check(commit(buyer.token,{delete:root+req+'/items/line'}),403);
  await check(commit(buyer.token,log('submit',3)),403);
});
test('registered device codes are immutable',async () => {
  await check(commit(buyer.token,write('deviceCodes/'+code,{registeredBy:buyer.uid,createdAt:ts})),403);
  await check(commit(buyer.token,{delete:root+'deviceCodes/'+code}),403);
});

async function submitted(suffix) {
  const rid = id + '-' + suffix;
  await check(commit('owner', write('requisitions/' + rid, {...header(), requisitionNo:rid, status:'submitted', revision:2})));
  return rid;
}

function actionLog(rid, actor, action, revision) {
  return write('activityLogs/' + rid + '_' + action + '_' + revision, {
    action, entityType:'requisition', entityId:rid, description:action, userId:actor.uid,
    oldValues:null, newValues:null, createdAt:ts,
  });
}

function decisionBatch(rid, actor, status, revision, ids, onBehalf = false) {
  const path = 'requisitions/' + rid;
  const round = 'round-' + revision;
  return [
    write(path, {status, revision}, true),
    write(path + '/reviews/' + round, {decision:status === 'draft' ? 'returned_for_revision' : status,
      reviewerName:'Maria Reyes', recordedBy:actor.uid, scanIds:ids, remarks:'Paper decision', decidedAt:ts,
      ...(onBehalf ? {recordedOnBehalfOfManager:true} : {})}),
    actionLog(rid, actor, status === 'approved' ? 'approve' : status === 'draft' ? 'return_for_revision' : 'cancel', revision),
    ...ids.map((pageId, i) => write('scans/' + pageId, {requisitionId:rid, reviewId:round, page:i + 1,
      mimeType:'image/jpeg', dataBase64:'/9j/2Q==', createdAt:ts})),
  ];
}

test('approval requires a new matching review, audit entry and signed page in the same batch', async () => {
  const rid = await submitted('proof');
  const ids = [rid + '-one', rid + '-two'];
  const batch = decisionBatch(rid, admin, 'approved', 3, ids);
  await check(commit(null, ...batch), 403);
  await check(commit(admin.token, ...decisionBatch(rid, admin, 'approved', 3, [])), 403);
  await check(commit(admin.token, ...batch.slice(0,3)), 403);
  await check(commit(admin.token, ...batch.filter((_,i) => i !== 1)), 403);
  await check(commit(admin.token, ...batch.filter((_,i) => i !== 2)), 403);
  await check(commit(buyer.token, ...batch), 403);
  const wrongPage = structuredClone(batch);
  wrongPage[4].update.fields.page = value(1);
  await check(commit(admin.token, ...wrongPage), 403);
  const wrongOwner = structuredClone(batch);
  wrongOwner[3].update.fields.requisitionId = value('different');
  await check(commit(admin.token, ...wrongOwner), 403);
  const tooLarge = structuredClone(batch);
  tooLarge[3].update.fields.dataBase64 = value('/9j/' + 'A'.repeat(533332));
  await check(commit(admin.token, ...tooLarge), 403);
  const boundary = structuredClone(batch);
  boundary[3].update.fields.dataBase64 = value('/9j/' + 'A'.repeat(533330) + '==');
  await check(commit(admin.token, ...boundary));
  await check(fetch(db + '/scans/' + ids[0], {headers:{Authorization:'Bearer ' + buyer.token}}));
  await check(fetch(db + '/scans?pageSize=1', {headers:{Authorization:'Bearer ' + admin.token}}), 403);
  await check(fetch(db + '/scans/' + ids[0]), 403);
  await check(commit(admin.token, write('scans/' + ids[0], {page:2}, true)), 403);
  await check(commit(buyer.token, {delete:root + 'scans/' + ids[0]}), 403);
  const review = 'requisitions/' + rid + '/reviews/round-3';
  await check(commit(admin.token, write(review, {remarks:'changed'}, true)), 403);
  await check(commit(admin.token, {delete:root + review}), 403);
  await check(commit(buyer.token, ...decisionBatch(rid, buyer, 'denied', 3, [])), 403);
});

test('manager can return and cancel, but cannot approve their own requisition', async () => {
  const rid = await submitted('rounds');
  const path = 'requisitions/' + rid;
  await check(commit(buyer.token, ...decisionBatch(rid, buyer, 'draft', 3, [])), 403);
  const noReason = decisionBatch(rid, manager, 'draft', 3, []);
  noReason[1].update.fields.remarks = value('   ');
  await check(commit(manager.token, ...noReason), 403);
  await check(commit(manager.token, ...decisionBatch(rid, manager, 'draft', 3, [])));
  await check(commit(buyer.token, write(path, {status:'submitted', revision:4}, true), actionLog(rid,buyer,'submit',4)));
  await check(commit(manager.token, ...decisionBatch(rid, manager, 'cancelled', 5, [])));
  for (const version of [3,5]) {
    await check(fetch(db + '/' + path + '/reviews/round-' + version, {headers:{Authorization:'Bearer ' + buyer.token}}));
  }
  const own = await submitted('self-review');
  await check(commit('owner', write('requisitions/' + own,{preparedBy:manager.uid},true)));
  await check(commit(manager.token, ...decisionBatch(own, manager, 'approved', 3, [own+'-manager'])),403);
  await check(commit(admin.token, ...decisionBatch(own, admin, 'approved', 3, [own+'-admin'])));
  const other = await submitted('manager-approves');
  await check(commit(manager.token, ...decisionBatch(other, manager, 'approved', 3, [other+'-page'])));
  const legacy = await submitted('legacy-denial');
  const legacyPath = 'requisitions/' + legacy;
  await check(commit('owner',write(legacyPath,{status:'denied'},true)));
  await check(commit(buyer.token,write(legacyPath,{status:'draft',revision:3},true),actionLog(legacy,buyer,'return_for_revision',3)),403);
  await check(commit(manager.token,write(legacyPath,{status:'draft',revision:3},true),actionLog(legacy,manager,'return_for_revision',3)));
});

test('procurement staff record signed manager decisions with their own audit identity', async () => {
  const approved = await submitted('staff-approval');
  const signed = decisionBatch(approved, buyer, 'approved', 3, [approved+'-signed'], true);
  await check(commit(buyer.token, ...decisionBatch(approved, buyer, 'approved', 3, [], true)), 403);
  await check(commit(buyer.token, ...decisionBatch(approved, buyer, 'approved', 3, [approved+'-signed'])), 403);
  await check(commit(buyer.token, ...signed));
  const returned = await submitted('staff-return');
  await check(commit(buyer.token, ...decisionBatch(returned, buyer, 'draft', 3, [], true)), 403);
  await check(commit(buyer.token, ...decisionBatch(returned, buyer, 'draft', 3, [returned+'-signed'], true)));
  const managerOnly = await submitted('manager-flag');
  await check(commit(manager.token, ...decisionBatch(managerOnly, manager, 'approved', 3, [managerOnly+'-signed'], true)), 403);
});

function assignmentLog(rid, assignmentId, actor, action, sequence, values) {
  return write('activityLogs/' + rid + '_' + assignmentId + '_' + sequence, {
    action, entityType:'requisitionAssignment', entityId:assignmentId, description:action,
    userId:actor.uid, oldValues:null, newValues:{requisitionId:rid,...values}, createdAt:ts,
  });
}

test('purchasing requires paired assignment, cash, receipt and one reconciliation batch', async () => {
  const rid = id + '-purchasing';
  const path = 'requisitions/' + rid;
  const assignment = path + '/assignments/a1';
  const receipt = assignment + '/receipts/legacy-dry';
  await check(commit('owner',
    write(path, {...header(), requisitionNo:rid, status:'approved', revision:3}),
    write('suppliers/walkin', {name:'Walk-in market',isRegular:false,phone:null,currentGrade:null}),
    write('consolidators/c1', {name:'Consolidator One',isActive:true,phone:null}),
    write('inventoryItems/beans', {name:'Beans',category:'bean',variant:'dried',unit:'g',sizeG:null,quantityOnHand:20,reorderLevel:10}),
    write('inventoryItems/film', {name:'Film',category:'packaging',variant:'pouch',unit:'pcs',quantityOnHand:0,reorderLevel:0}),
    write('inventoryItems/intake', {name:'Intake',category:'bean',variant:'fermented',unit:'g',sizeG:null,quantityOnHand:0,reorderLevel:0})));
  const assigned = write(assignment, {consolidatorId:'c1',consolidatorName:'Consolidator One',
    supplierId:'walkin',supplierName:'Walk-in market',assignedAt:ts,status:'assigned',receiptIds:[]});
  const headerUpdate = write(path, {assignmentIds:['a1'],openAssignmentCount:1,lastAssignmentId:'a1',revision:4}, true);
  await check(commit(admin.token, assigned),403);
  await check(commit(admin.token, headerUpdate, assigned, actionLog(rid,admin,'assign',4)));
  const secondAssignment = path + '/assignments/a2';
  const secondHeader = write(path, {
    assignmentIds:['a1','a2'],openAssignmentCount:2,lastAssignmentId:'a2',revision:5,
  }, true);
  await check(commit(admin.token, secondHeader,
    write(secondAssignment, {consolidatorId:'c1',consolidatorName:'Consolidator One',
      supplierId:'walkin',supplierName:'Walk-in market',assignedAt:ts,
      status:'assigned',receiptIds:[]}),
    actionLog(rid,admin,'assign',5)),403);
  const purchase = write(path,{status:'purchased',revision:5,purchaseProofAssignmentId:'a1'},true);
  const purchaseLog = actionLog(rid,buyer,'purchase',5);
  await check(commit(buyer.token,purchase,purchaseLog),403);
  const issuance = write(assignment, {status:'issued',amountIssued:600,
    issuedByName:'Cashier',issuedRecordedBy:buyer.uid,issuedAt:ts,acknowledgmentReceiptNo:null},true);
  await check(commit(buyer.token,issuance),403);
  await check(commit(buyer.token,issuance,
    assignmentLog(rid,'a1',buyer,'issue_cash','issue',{amountIssued:600,cashierName:'Cashier'})));
  await check(commit(buyer.token,purchase,purchaseLog),403);
  const first = write(assignment + '/receipts/r1',{receiptNo:'OR-1',itemId:'film',itemName:'Film',quantity:5,unitPrice:80});
  const second = write(assignment+'/receipts/r2',{receiptNo:'OR-2',itemId:'intake',itemName:'Intake',quantity:2,unitPrice:80250,pricingUnit:'kg'});
  const receiptLog = assignmentLog(rid,'a1',admin,'record_receipts','receipts_2',
    {receiptNo:'OR-1',lineCount:2,receiptTotalCentavos:561});
  const append = write(assignment,{receiptIds:['r1','r2'],receiptTotalCentavos:561},true);
  const wrongTotal = write(assignment,{receiptIds:['r1','r2'],receiptTotalCentavos:560},true);
  await check(commit(admin.token,append,first,second),403);
  await check(commit(admin.token,append,first,receiptLog),403);
  await check(commit(admin.token,wrongTotal,first,second,receiptLog),403);
  await check(commit(admin.token,append,first,second,receiptLog));
  const receivingQueue = (token) => fetch(db+':runQuery', {
    method:'POST', headers:{'Content-Type':'application/json',
      ...(token ? {Authorization:'Bearer '+token} : {})},
    body:JSON.stringify({structuredQuery:{from:[{collectionId:'receipts',allDescendants:true}],
      orderBy:[{field:{fieldPath:'__name__'},direction:'ASCENDING'}],limit:50}}),
  });
  await check(receivingQueue(admin.token));
  await check(receivingQueue(buyer.token));
  await check(receivingQueue(null),403);
  await check(commit(buyer.token, write(path,{status:'purchased',revision:5},true)),403);
  await check(commit(buyer.token, write(path,{status:'reconciled',revision:5},true)),403);
  await check(commit(buyer.token,purchase,purchaseLog));
  const reconciliation = [
    write(assignment,{status:'reconciled',amountReturned:40,reconciledByName:'Officer',
      reconciledRecordedBy:admin.uid,reconciledAt:ts,reconciledReceiptIds:['r1','r2'],
      cashDifferenceCentavos:-1,cashOverrideBy:admin.uid,cashOverrideReason:'Documented excess change'},true),
    write(path,{status:'reconciled',openAssignmentCount:0,lastAssignmentId:'a1',revision:6},true),
    actionLog(rid,admin,'reconcile',6),
    write('alerts/' + rid + '-reconciled', {userId:buyer.uid,type:'requisition',
      title:'Requisition reconciled',message:rid + ' has been fully reconciled.',
      targetType:'requisition',targetId:rid,isRead:false,createdAt:ts}),
  ];
  const staleReceipts = structuredClone(reconciliation);
  staleReceipts[0].update.fields.reconciledReceiptIds = value(['r1']);
  await check(commit(admin.token,...staleReceipts),403);
  const withoutReason = structuredClone(reconciliation);
  withoutReason[0].update.fields.cashOverrideReason = value('   ');
  await check(commit(admin.token,...withoutReason),403);
  const wrongDifference = structuredClone(reconciliation);
  wrongDifference[0].update.fields.cashDifferenceCentavos = value(0);
  await check(commit(admin.token,...wrongDifference),403);
  const unauthorized = structuredClone(reconciliation);
  unauthorized[0].update.fields.reconciledRecordedBy = value(buyer.uid);
  unauthorized[0].update.fields.cashOverrideBy = value(buyer.uid);
  unauthorized[2] = actionLog(rid,buyer,'reconcile',6);
  await check(commit(buyer.token,...unauthorized),403);
  await check(commit(admin.token,...reconciliation));
  await check(commit(admin.token,...reconciliation),403);
  await check(commit(null,write('stockMovements/other',{itemId:'beans'})),403);
  const inventory = await (await fetch(db+'/inventoryItems/beans',{headers:{Authorization:'Bearer '+admin.token}})).json();
  assert.equal(inventory.fields.quantityOnHand.integerValue,'20');
  // Historic dried receipts predate supplier quotes and can still be received.
  await check(commit('owner', write(receipt, {receiptNo:'OR-LEGACY',itemId:'beans',itemName:'Beans',quantity:5,unitPrice:80})));
  await check(fetch(db+'/'+receipt, {headers:{Authorization:'Bearer '+buyer.token}}));
  const deliveryId = 'd1-'+code;
  const movementId = 'purchase_a1_'+deliveryId;
  const receiving = receipt + '/receivings/'+deliveryId;
  const delivery = [
    write(receiving,{quantity:3,recordedBy:admin.uid,receivedAt:ts,note:'Partial delivery',
      beanType:'dry',purchaseWeightG:5,varianceG:-2,varianceType:'shortage',
      discrepancyStatus:'open',discrepancyNote:'Partial delivery',storageLocation:'Rack R-03',storageBatchId:deliveryId}),
    write('storageBatches/'+deliveryId,{batchCode:'DR-'+deliveryId,
      receiptPath:receipt,receivingId:deliveryId,weightG:3,storageLocation:'Rack R-03',receivedAt:ts,
      status:'stored',stockMovementId:movementId,discrepancyG:-2,recordedBy:admin.uid}),
    write(receipt,{receivedQuantity:3,lastReceivingId:deliveryId},true),
    write('stockMovements/'+movementId,{itemId:'beans',itemName:'Beans',userId:admin.uid,
      type:'in',quantity:3,reason:'Received purchase receipt OR-1',
      receiptPath:receipt,receivingId:deliveryId,storageBatchId:deliveryId,createdAt:ts}),
    write('inventoryItems/beans',{quantityOnHand:23,lastMovementId:movementId},true),
  ];
  const blankRack = structuredClone(delivery);
  blankRack[0].update.fields.storageLocation = value('');
  blankRack[1].update.fields.storageLocation = value('');
  await check(commit(admin.token,...blankRack),403);
  await check(commit(admin.token,...delivery.filter((_,index) => index !== 1)),403);
  await check(commit(admin.token,...delivery));
  await check(commit(admin.token,...delivery),403);
  await check(commit(admin.token,write(receipt,{receivedQuantity:6,lastReceivingId:'d2'},true)),403);
  const wetReceipt = assignment + '/receipts/r2';
  await check(commit('owner', write('fermentationBatches/wet-box', {
    userId:admin.uid,wetWeightG:2,startedAt:ts,durationHours:144,endsAt:ts,
    status:'fermenting',batchCode:'FB-261209-A1',
  })));
  await check(commit(admin.token,
    write(wetReceipt+'/receivings/w1',{quantity:2,recordedBy:admin.uid,
      receivedAt:ts,note:'Wet beans',fermentationBatchId:'wet-box'}),
    write(wetReceipt,{receivedQuantity:2,lastReceivingId:'w1'},true),
    write('fermentationBatches/wet-box',{receiptPath:wetReceipt},true)));
  const afterWet = await (await fetch(db+'/inventoryItems/beans',
    {headers:{Authorization:'Bearer '+admin.token}})).json();
  assert.equal(afterWet.fields.quantityOnHand.integerValue,'23');
  const manual = write('stockMovements/manual-r1',{itemId:'beans',itemName:'Beans',userId:admin.uid,
    type:'in',quantity:3,reason:'Manual receipt',createdAt:ts});
  await check(commit(admin.token, manual),403);
  await check(commit(admin.token, manual,
    write('inventoryItems/beans',{quantityOnHand:26,lastMovementId:'manual-r1'},true)));
  await check(commit(admin.token, manual,
    write('inventoryItems/beans',{quantityOnHand:29,lastMovementId:'manual-r1'},true)),403);
});

test('regular suppliers require an acknowledgment number when cash is issued', async () => {
  const rid = id + '-regular';
  const path = 'requisitions/' + rid;
  const assignment = path + '/assignments/a1';
  await check(commit('owner', write(path, {...header(), requisitionNo:rid, status:'approved', revision:3}),
    write('suppliers/regular', {name:'Regular supplier',isRegular:true}),
    write('consolidators/c1', {name:'Consolidator One',isActive:true,phone:null})));
  await check(commit(admin.token,
    write(path, {assignmentIds:['a1'],openAssignmentCount:1,lastAssignmentId:'a1',revision:4}, true),
    write(assignment, {consolidatorId:'c1',consolidatorName:'Consolidator One',
      supplierId:'regular',supplierName:'Regular supplier',assignedAt:ts,status:'assigned',receiptIds:[]}),
    actionLog(rid,admin,'assign',4)));
  const issued = {status:'issued',amountIssued:1000,issuedByName:'Cashier',
    issuedRecordedBy:buyer.uid,issuedAt:ts};
  const audit = assignmentLog(rid,'a1',buyer,'issue_cash','issue',{amountIssued:1000,cashierName:'Cashier'});
  await check(commit(buyer.token,write(assignment,{...issued,acknowledgmentReceiptNo:null},true),audit),403);
  await check(commit(buyer.token,write(assignment,{...issued,acknowledgmentReceiptNo:'ACK-1'},true),audit));
});

test('seller approval is admin-only and defect summaries require a matching inspection', async () => {
  const supplierId = 'seller-' + code;
  const supplier = 'suppliers/' + supplierId;
  const inspectionId = 'inspection-' + code;
  const contact = {name:'Dry bean supplier',nameLower:'dry bean supplier',supplierType:'regular',
    isRegular:true,isActive:true,isApproved:false,createdBy:admin.uid};
  await check(commit(buyer.token,write(supplier,{...contact,isApproved:true})),403);
  const createContact = write(supplier,contact);
  createContact.updateTransforms = ['createdAt','updatedAt'].map(fieldPath => ({fieldPath,setToServerValue:'REQUEST_TIME'}));
  await check(commit(buyer.token,createContact),403);
  await check(commit(admin.token,createContact));
  const approval = actor => {
    const change = write(supplier,{
      isApproved:true,approvedBy:actor.uid,approvalNote:'Verified seller',
    },true);
    change.updateTransforms = [{fieldPath:'approvedAt',setToServerValue:'REQUEST_TIME'}];
    return change;
  };
  await check(commit(buyer.token,approval(buyer)),403);
  await check(commit(admin.token,approval(admin)));
  const record = {
    supplierId,supplierName:contact.name,inspectedBy:buyer.uid,receiptPath:null,
    totalWeightG:3000,defectiveWeightG:100,defectRateBps:333,grade:'A',inspectedAt:ts,
  };
  const inspection = 'inspections/' + inspectionId;
  const summary = write(supplier,{
    currentGrade:'A',defectRateBps:333,defectSampleCount:1,lastInspectionAt:ts,
    lastQualityWriteId:inspectionId,
  },true);
  await check(commit(buyer.token,summary),403);
  await check(commit(buyer.token,write(inspection,record)),403);
  await check(commit(buyer.token,summary,write(inspection,{...record,defectRateBps:334})),403);
  await check(commit(buyer.token,summary,write(inspection,record)));
  await check(commit(buyer.token,write(inspection,{grade:'C'},true)),403);
});

test('cash reconciliation permits exact balance for an officer and verifies legacy receipts', async () => {
  const rid = id + '-legacy-balanced';
  const path = 'requisitions/' + rid;
  const assignment = path + '/assignments/legacy';
  await check(commit('owner',
    write(path,{...header(),requisitionNo:rid,status:'purchased',revision:5,
      assignmentIds:['legacy'],openAssignmentCount:1,lastAssignmentId:'legacy'}),
    write(assignment,{consolidatorId:'c1',consolidatorName:'Consolidator One',
      supplierId:'walkin',supplierName:'Walk-in market',assignedAt:ts,status:'issued',
      amountIssued:1000,receiptIds:['first','second']}),
    write(assignment+'/receipts/first',{quantity:2505,unitPrice:100,pricingUnit:'kg'}),
    write(assignment+'/receipts/second',{quantity:2,unitPrice:100})));
  // 250.5 centavos rounds up to 251, so persisted receipts total 451.
  const change = amount => [
    write(assignment,{status:'reconciled',amountReturned:amount,
      reconciledByName:'Cashier',reconciledRecordedBy:buyer.uid,reconciledAt:ts,
      reconciledReceiptIds:['first','second'],cashDifferenceCentavos:0},true),
    write(path,{status:'reconciled',openAssignmentCount:0,lastAssignmentId:'legacy',revision:6},true),
    actionLog(rid,buyer,'reconcile',6),
  ];
  await check(commit(buyer.token,...change(550)),403);
  await check(commit(buyer.token,write(assignment,{receiptTotalCentavos:450},true)),403);
  await check(commit(buyer.token,write(assignment,{receiptTotalCentavos:451},true)));
  await check(commit(buyer.token,...change(549)));
});

test('dry quotes require approved sellers, paired signed selection, and receipt terms', async () => {
  const rid = id + '-quotes';
  const path = 'requisitions/' + rid;
  const assignment = path + '/assignments/dry';
  const quote = assignment + '/quotes/alternate';
  const originalSupplier = {supplierId:'original-dry',supplierName:'Santiago Cacao Farm'};
  const alternateSupplier = {supplierId:'alternate-dry',supplierName:'Mendoza Cacao Farm'};
  const blockedSupplier = {supplierId:'blocked-dry',supplierName:'Garcia Cacao Farm'};
  await check(commit('owner',
    write(path,{...header(),requisitionNo:rid,status:'approved',revision:3}),
    write(path+'/items/line',{itemId:'beans',itemName:'Beans',kind:'dryBeans',pricingUnit:'kg',
      quantityRequested:20000,estimatedUnitPrice:10000}),
    write('inventoryItems/beans',{name:'Beans',category:'bean',variant:'dried',unit:'g',quantityOnHand:20,reorderLevel:10}),
    write('consolidators/dry-buyer',{name:'Luis Santos',isActive:true}),
    ...[originalSupplier,alternateSupplier,blockedSupplier].map((seller) => write('suppliers/'+seller.supplierId,
      {name:seller.supplierName,isRegular:false,isApproved:seller !== blockedSupplier})),
  ));

  const newAssignment = (seller) => write(assignment,{...(seller === blockedSupplier ? seller : {}),consolidatorId:'dry-buyer',
    consolidatorName:'Luis Santos',assignedAt:ts,status:'assigned',receiptIds:[],
    dryLineId:'line',dryItemId:'beans'});
  const headerUpdate = write(path,{assignmentIds:['dry'],openAssignmentCount:1,lastAssignmentId:'dry',revision:4},true);
  const assignLog = actionLog(rid,buyer,'assign',4);
  await check(commit(buyer.token,headerUpdate,newAssignment(blockedSupplier),assignLog),403);
  await check(commit(buyer.token,headerUpdate,newAssignment(originalSupplier),assignLog));

  const request = (doc,seller) => write(doc,{...seller,quantityG:20000,status:'requested',
    notes:'Dry stock request',recordedBy:buyer.uid,createdAt:ts});
  await check(commit(buyer.token,request(quote,blockedSupplier)),403);
  const rejected = assignment+'/quotes/original';
  await check(commit(buyer.token,request(rejected,originalSupplier)));
  await check(commit(buyer.token,write(rejected,{status:'declined',declineReason:'   '},true)),403);
  await check(commit(buyer.token,write(rejected,{status:'declined',declineReason:'Seller unavailable'},true)));
  await check(commit(buyer.token,request(quote,alternateSupplier)));

  const issue = write(assignment,{status:'issued',amountIssued:200000,issuedByName:'Cashier',
    issuedRecordedBy:buyer.uid,issuedAt:ts,acknowledgmentReceiptNo:null},true);
  const issueLog = assignmentLog(rid,'dry',buyer,'issue_cash','issue',{amountIssued:200000,cashierName:'Cashier'});
  await check(commit(buyer.token,issue,issueLog),403);
  const terms = {status:'agreed',quantityG:18000,pricePerKg:10000,agreedAt:ts,agreementReference:'Signed quote Q-27'};
  const selected = write(assignment,{agreedQuoteId:'alternate',agreedQuantityG:18000,agreedPricePerKg:10000},true);
  await check(commit(buyer.token,selected),403);
  await check(commit(buyer.token,write(quote,terms,true)),403);
  await check(commit(buyer.token,write(quote,{...terms,agreementReference:' '},true),selected),403);
  await check(commit(buyer.token,write(quote,{...terms,pricePerKg:12000},true),selected),403);
  await check(commit(buyer.token,write(quote,terms,true),selected));
  await check(commit(buyer.token,write(quote,{pricePerKg:11000},true)),403);
  await check(commit(buyer.token,request(assignment+'/quotes/late',originalSupplier)),403);
  await check(commit('owner',write('suppliers/'+alternateSupplier.supplierId,{isApproved:false},true)));
  await check(commit(buyer.token,issue,issueLog),403);
  await check(commit('owner',write('suppliers/'+alternateSupplier.supplierId,{isApproved:true},true)));
  await check(commit(buyer.token,issue,issueLog));

  const purchaseReceipt = assignment+'/receipts/alternate';
  const receiptData = {receiptNo:'OR-27',itemId:'beans',itemName:'Beans',quantity:17000,
    pricingUnit:'kg',unitPrice:10000,quoteId:'alternate'};
  function receiveReceipt(overrides, total = 170000) {
    return [
      write(assignment,{receiptIds:['alternate'],receiptTotalCentavos:total},true),
      write(purchaseReceipt,{...receiptData,...overrides}),
      assignmentLog(rid,'dry',buyer,'record_receipts','receipts_1',{receiptNo:'OR-27',lineCount:1,receiptTotalCentavos:total}),
    ];
  }
  await check(commit(buyer.token,...receiveReceipt({quoteId:'original'})),403);
  await check(commit(buyer.token,...receiveReceipt({unitPrice:11000},187000)),403);
  await check(commit(buyer.token,...receiveReceipt({quantity:19000},190000)),403);
  await check(commit(buyer.token,...receiveReceipt({})),403);
  // A quote-only receipt saved by an earlier version remains valid purchase proof.
  await check(commit('owner', ...receiveReceipt({}).slice(0, 2)));
  await check(fetch(db+'/'+purchaseReceipt,{headers:{Authorization:'Bearer '+buyer.token}}));
  await check(commit(buyer.token,write(path,{status:'purchased',revision:5,purchaseProofAssignmentId:'dry'},true),
    actionLog(rid,buyer,'purchase',5)));
  const purchasedQueue = await fetch(db+':runQuery', {
    method:'POST', headers:{'Content-Type':'application/json',Authorization:'Bearer '+buyer.token},
    body:JSON.stringify({structuredQuery:{from:[{collectionId:'requisitions'}],
      where:{fieldFilter:{field:{fieldPath:'status'},op:'EQUAL',value:{stringValue:'purchased'}}},
      limit:50}}),
  });
  const purchasedRows = await purchasedQueue.text();
  assert.equal(purchasedQueue.status,200,purchasedRows);
  assert.match(purchasedRows,new RegExp(rid));
  await check(fetch(db+'/'+quote,{headers:{Authorization:'Bearer '+buyer.token}}));
  await check(fetch(db+'/'+quote),403);
});

test('pickup QA requires an agreed dry quote, consistent weights and a linked replacement history', async () => {
  const rid = id + '-pickup';
  const path = 'requisitions/' + rid;
  const assignment = path + '/assignments/dry';
  const wetAssignment = path + '/assignments/wet';
  const legacyInspection = 'inspections/' + rid;
  const qa = 'inspections/';
  const seller = {supplierId:'pickup-seller-'+code,supplierName:'Pickup seller'};
  const supplierPath = 'suppliers/'+seller.supplierId;
  const firstId = code+'-initial';
  const replacementId = code+'-replacement';
  const finalId = code+'-final';
  const lateId = code+'-late';
  const receiptPath = assignment+'/receipts/selected';
  const terms = {agreedQuoteId:'selected',agreedQuantityG:20000,agreedPricePerKg:10000};
  const assigned = {...seller,consolidatorId:'buyer',consolidatorName:'Buyer',status:'issued',
    assignedAt:ts,receiptIds:[]};
  const quote = {...seller,status:'agreed',quantityG:20000,pricePerKg:10000,
    recordedBy:buyer.uid,createdAt:ts,agreedAt:ts,notes:'',agreementReference:'Signed'};
  await check(commit('owner',
    write(path,{...header(),requisitionNo:rid,status:'approved',assignmentIds:['dry','wet']}),
    write(supplierPath,{name:seller.supplierName,isRegular:false,isApproved:true}),
    write(assignment,{...assigned,dryLineId:'line',dryItemId:'beans'}),
    write(assignment+'/quotes/selected',{...quote,status:'requested'}),
    write(wetAssignment,{...assigned,...terms}),
    write(wetAssignment+'/quotes/selected',quote),
    write(legacyInspection,{...seller,totalWeightG:1000,defectiveWeightG:0,
      grade:'A',inspectedBy:buyer.uid,inspectedAt:ts}),
    write(wetAssignment+'/receipts/legacy',{receiptNo:'OR-1',itemId:'beans',
      itemName:'Beans',quantity:1000,unitPrice:10000,pricingUnit:'kg'}),
  ));
  const result = {
    ...seller,quoteId:'selected',inspectedBy:buyer.uid,
    requisitionId:rid,consolidatorName:'Buyer',stage:'pickup',beanType:'dry',
    totalWeightG:19000,acceptedWeightG:18000,rejectedWeightG:1000,defectiveWeightG:1000,
    defectRateBps:526,grade:'B',outcome:'partiallyAccepted',
    moldWeightG:500,insectWeightG:300,moistureIssue:true,foreignMatterWeightG:200,
    replacementRequired:true,notes:'Replace affected beans',
  };
  const append = (inspectionId, changes = {}, purchase = assignment) => {
    const data = {...result,assignmentId:purchase.split('/').at(-1),...changes};
    const inspection = write(qa+inspectionId,data);
    inspection.updateTransforms = [{fieldPath:'inspectedAt',setToServerValue:'REQUEST_TIME'}];
    if (data.previousInspectionId) {
      inspection.updateTransforms.push({fieldPath:'replacedAt',setToServerValue:'REQUEST_TIME'});
    }
    const summary = write(supplierPath,{lastQualityWriteId:inspectionId,currentGrade:'A',
      defectRateBps:454,defectSampleCount:2},true);
    summary.updateTransforms = [{fieldPath:'lastInspectionAt',setToServerValue:'REQUEST_TIME'}];
    const log = write('activityLogs/pickup_'+inspectionId,{userId:buyer.uid,action:'create',
      entityType:'Inspection',entityId:inspectionId,description:'Pickup inspection',createdAt:ts,
      newValues: Object.fromEntries(['requisitionId','assignmentId','quoteId','supplierId',
        'outcome','totalWeightG','defectiveWeightG','grade'].map(key => [key,data[key]]))});
    return [inspection,write(purchase,{latestPickupInspectionId:inspectionId},true),summary,log];
  };
  await check(commit(buyer.token,...append(firstId)),403);
  await check(commit('owner',write(assignment,terms,true)));
  await check(commit(buyer.token,...append(firstId)),403);
  await check(commit('owner',write(assignment+'/quotes/selected',quote)));
  await check(commit(buyer.token,...append(firstId,{},wetAssignment)),403);
  for (const changes of [
    {quoteId:'other'}, {supplierId:'wrong-seller'}, {inspectedBy:admin.uid},
    {acceptedWeightG:18001}, {rejectedWeightG:-1}, {outcome:'accepted'}, {defectRateBps:527},
    {moldWeightG:-1}, {insectWeightG:301}, {moistureIssue:'false'}, {extra:true},
    {reinspectionOf:'some-other-pickup'}, {receiptId:'selected',receiptPath},
    {rejectedWeightG:0,defectiveWeightG:0,defectRateBps:0,acceptedWeightG:19000,
      moldWeightG:0,insectWeightG:0,foreignMatterWeightG:0,outcome:'accepted'},
  ]) {
    await check(commit(buyer.token,...append(firstId,changes)),403);
  }
  const initial = append(firstId,{supplierSignatureName:'Seller',signatureScanId:'signature'});
  const evidencePath = qa+firstId+'/evidence/signature';
  const evidence = write(evidencePath,{mimeType:'image/jpeg',dataBase64:'/9j/2Q=='});
  await check(commit(buyer.token,...initial),403);
  await check(commit(buyer.token,evidence),403);
  for (const missing of initial.keys()) {
    await check(commit(buyer.token,...initial.filter((_,index) => index !== missing),evidence),403);
  }
  await check(commit(buyer.token,...initial,write(evidencePath,{mimeType:'image/jpeg',dataBase64:'QUJDRA=='})),403);
  await check(commit(buyer.token,...initial,evidence));
  await check(commit(buyer.token,...initial,evidence),403);
  await check(commit(buyer.token,write(qa+firstId,{moldWeightG:0},true)),403);

  const verify = (id, grams) => write(qa+id,{acceptedThroughG:grams},true);
  const pay = (inspectionId, quantity, overrides = {}, total = quantity * 10) => [
    write(assignment,{receiptIds:['selected'],receiptTotalCentavos:total,
      dryPaymentInspectionId:inspectionId},true),
    write(receiptPath,{receiptNo:'OR-PICKUP',itemId:'beans',itemName:'Beans',quantity,
      unitPrice:10000,pricingUnit:'kg',quoteId:'selected',pickupInspectionId:inspectionId,...overrides}),
    assignmentLog(rid,'dry',buyer,'record_receipts','receipts_1',
      {receiptNo:'OR-PICKUP',lineCount:1,receiptTotalCentavos:total}),
  ];
  await check(commit(buyer.token,verify(firstId,19000)),403);
  await check(commit(buyer.token,verify(firstId,18000)));
  await check(commit(buyer.token,...pay(firstId,18000)),403);

  const replacement = {
    reinspectionOf:firstId,previousInspectionId:firstId,
    totalWeightG:1000,acceptedWeightG:0,rejectedWeightG:1000,defectiveWeightG:1000,
    defectRateBps:10000,grade:'D',outcome:'rejected',
  };
  await check(commit(buyer.token,...append(replacementId,{...replacement,reinspectionOf:'elsewhere'})),403);
  await check(commit(buyer.token,...append(replacementId,{...replacement,previousInspectionId:'elsewhere'})),403);
  await check(commit(buyer.token,...append(replacementId,{...replacement,receiptPath:'elsewhere'})),403);
  await check(commit(buyer.token,...append(replacementId,{...replacement,totalWeightG:1001,
    rejectedWeightG:1001,defectiveWeightG:1001})),403);
  await check(commit(buyer.token,
    ...append(replacementId,{...replacement,supplierSignatureName:'Seller',signatureScanId:'signature'}),
    write(qa+replacementId+'/evidence/signature',{mimeType:'image/jpeg',dataBase64:'/9j/2Q=='}),
  ));
  const accepted = {...replacement,previousInspectionId:replacementId,acceptedWeightG:1000,
    rejectedWeightG:0,defectiveWeightG:0,defectRateBps:0,grade:'A',outcome:'accepted',
    replacementRequired:false,moldWeightG:0,insectWeightG:0,foreignMatterWeightG:0,moistureIssue:false};
  await check(commit(buyer.token,...append(finalId,{...accepted,previousInspectionId:firstId})),403);
  await check(commit(buyer.token,...append(finalId,accepted)));
  await check(commit(buyer.token,...append(lateId,{...accepted,previousInspectionId:finalId})),403);
  await check(commit(buyer.token,...pay(finalId,19000)),403);
  await check(commit(buyer.token,verify(finalId,19000)),403);
  await check(commit(buyer.token,verify(replacementId,19000)),403);
  await check(commit(buyer.token,verify(replacementId,18000)));
  await check(commit(buyer.token,verify(finalId,20000)),403);
  await check(commit(buyer.token,verify(finalId,19000)));
  await check(commit(buyer.token,...pay(firstId,18000)),403);
  await check(commit(buyer.token,...pay(finalId,20000)),403);
  await check(commit(buyer.token,...pay(finalId,1000)),403);
  await check(commit(buyer.token,...pay(finalId,19000,{unitPrice:10001})),403);
  await check(commit(buyer.token,...pay(finalId,19000,{pickupInspectionId:replacementId})),403);
  await check(commit(buyer.token,...pay(finalId,19000,{},190001)),403);
  await check(commit(buyer.token,...pay(finalId,19000)));
  await check(commit(buyer.token,...pay(finalId,19000)),403);

  const headers = {Authorization:'Bearer '+buyer.token};
  for (const doc of [qa+firstId,qa+replacementId,qa+finalId,evidencePath,legacyInspection,
    wetAssignment,wetAssignment+'/receipts/legacy', 'activityLogs/pickup_'+firstId]) {
    await check(fetch(db+'/'+doc,{headers}));
  }
  const supplier = await (await fetch(db+'/'+supplierPath,{headers})).json();
  assert.equal(supplier.fields.lastQualityWriteId.stringValue,finalId);
  await check(fetch(db+'/'+qa+firstId),403);
});

test('a fully rejected dry pickup closes with no receipt and reconciles the full advance', async () => {
  const rid = id+'-no-dry-purchase';
  const path = 'requisitions/'+rid;
  const assignment = path+'/assignments/dry';
  const inspectionId = code+'-all-rejected';
  const inspection = 'inspections/'+inspectionId;
  await check(commit('owner',
    write(path,{...header(),requisitionNo:rid,status:'approved',revision:4,
      assignmentIds:['dry'],openAssignmentCount:1,lastAssignmentId:'dry'}),
    write(assignment,{consolidatorId:'buyer',consolidatorName:'Buyer',supplierId:'seller',
      supplierName:'Seller',assignedAt:ts,status:'issued',amountIssued:10000,receiptIds:[],
      dryLineId:'line',dryItemId:'beans',agreedQuoteId:'quote',agreedQuantityG:1000,
      agreedPricePerKg:10000,latestPickupInspectionId:inspectionId}),
    write(inspection,{requisitionId:rid,assignmentId:'dry',quoteId:'quote',supplierId:'seller',
      stage:'pickup',beanType:'dry',outcome:'rejected',acceptedWeightG:0,
      totalWeightG:1000,rejectedWeightG:1000,replacementRequired:false}),
  ));
  const close = write(assignment,{dryPaymentInspectionId:inspectionId,receiptTotalCentavos:0},true);
  const audit = assignmentLog(rid,'dry',buyer,'record_no_dry_purchase','no_dry_purchase',
    {pickupInspectionId:inspectionId});
  await check(commit(buyer.token,close,audit),403);
  await check(commit(buyer.token,write(inspection,{acceptedThroughG:0},true)));
  await check(commit(buyer.token,close),403);
  await check(commit(buyer.token,close,audit));
  await check(commit(buyer.token,close,audit),403);
  await check(commit(buyer.token,write(path,{status:'purchased',revision:5,
    purchaseProofAssignmentId:'dry'},true),actionLog(rid,buyer,'purchase',5)));
  const settle = (amountReturned) => [
    write(assignment,{status:'reconciled',amountReturned,reconciledByName:'Cashier',
      reconciledRecordedBy:buyer.uid,reconciledAt:ts,reconciledReceiptIds:[],cashDifferenceCentavos:0},true),
    write(path,{status:'reconciled',revision:6,openAssignmentCount:0,lastAssignmentId:'dry'},true),
    actionLog(rid,buyer,'reconcile',6),
  ];
  await check(commit(buyer.token,...settle(9999)),403);
  await check(commit(buyer.token,...settle(10000)));
});
