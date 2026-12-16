'use strict';
// Do not expose before coordinated cutover.
module.exports=opts=>{const w=require('./daily_report_workspace')(opts);return {nkDailyWorkspaceState:w.state,nkSaveZoneDailyReport:w.saveGroup,nkSaveDailyDeclaration:w.saveDeclaration};};
