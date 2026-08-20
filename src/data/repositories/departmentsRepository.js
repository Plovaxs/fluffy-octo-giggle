import { supabase } from '../../supabaseClient';
import { runQuery, runMutation } from './apiClient';

// 🟩 CORE SERVICE: Organization Structure (see migrations/20260821_add_org_
// structure.sql) -- a self-referencing `departments` table (adjacency list
// via parent_id) future modules attach to for scoping (Wiki spaces,
// Communities, RBAC/search/files department grants). `profiles.department`
// (free text) stays in sync with `profiles.department_id` via DB triggers,
// so this repository is purely additive -- no existing call site needs to
// change to keep working.
export const departmentsRepository = {
    listAll: () => runQuery('departments.listAll', () =>
        supabase.from('departments').select('*').order('name')
    ),

    getById: (id) => runQuery(`departments.getById:${id}`, () =>
        supabase.from('departments').select('*').eq('id', id).maybeSingle()
    ),

    create: (patch) => runMutation('departments.create', () =>
        supabase.from('departments').insert([patch]).select().single()
    ),

    update: (id, patch) => runMutation('departments.update', () =>
        supabase.from('departments').update(patch).eq('id', id)
    ),

    remove: (id) => runMutation('departments.remove', () =>
        supabase.from('departments').delete().eq('id', id)
    ),
};
