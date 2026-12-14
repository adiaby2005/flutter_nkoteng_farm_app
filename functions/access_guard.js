'use strict';
function usable(p, context) {
  if (!p || p.active !== true || p.deletedAt != null || (Object.hasOwn(p,'passwordChangeRequired') && p.passwordChangeRequired !== false)) return false;
  if (Object.hasOwn(p,'passwordChangedAfter') && p.passwordChangedAfter !== 0) {
    const t = context?.auth?.token?.auth_time;
    if (!Number.isSafeInteger(p.passwordChangedAfter) || !Number.isSafeInteger(t) || t <= p.passwordChangedAfter) return false;
  }
  return true;
}
function isAdmin(p, context) { return usable(p, context) && p.role === 'ADMIN' && p.permissionProfileId == null; }
module.exports = {usable, isAdmin};
