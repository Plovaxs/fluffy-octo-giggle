import { supabase } from '../../supabaseClient';
import { runQuery, runMutation } from './apiClient';

// 🟩 CORE SERVICE: Roles & Permissions (see migrations/20260821b_add_roles_
// permissions.sql) -- purely additive on top of the existing is_supervisor()/
// is_team_lead()/current_user_role() split, which every existing table's RLS
// keeps using unchanged. This lets FUTURE modules (Wiki editors, Forum
// moderators, Community admins, ...) define their own scoped roles/
// permissions instead of hand-rolling a new SQL function per feature.
// Grants are optionally scoped to a department (departmentId null = org-wide).
export const rbacRepository = {
    listPermissions: () => runQuery('rbac.listPermissions', () =>
        supabase.from('permissions').select('*').order('key')
    ),

    listModuleRoles: (module) => runQuery(`rbac.listModuleRoles:${module ?? 'all'}`, () => {
        const query = supabase.from('module_roles').select('*').order('key');
        return module ? query.eq('module', module) : query;
    }),

    listUserModuleRoles: (userId) => runQuery(`rbac.listUserModuleRoles:${userId}`, () =>
        supabase.from('user_module_roles').select('*, module_roles(*), departments(*)').eq('user_id', userId)
    ),

    grantRole: ({ userId, moduleRoleId, departmentId = null }) => runMutation('rbac.grantRole', () =>
        supabase.from('user_module_roles').insert([{ user_id: userId, module_role_id: moduleRoleId, department_id: departmentId }]).select().single()
    ),

    revokeRole: (id) => runMutation('rbac.revokeRole', () =>
        supabase.from('user_module_roles').delete().eq('id', id)
    ),

    // 🟩 SECURITY: label includes both the permission key and department --
    // runQuery's in-flight dedup keys purely on this string, so two
    // different permission checks (or the same check for two different
    // departments) must never collapse into one shared promise/result.
    hasPermission: (key, departmentId = null) => runQuery(`rbac.hasPermission:${key}:${departmentId ?? 'global'}`, () =>
        supabase.rpc('has_permission', { p_permission_key: key, p_department_id: departmentId })
    ),
};
