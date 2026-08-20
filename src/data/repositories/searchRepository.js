import { supabase } from '../../supabaseClient';
import { runQuery, runMutation } from './apiClient';

// 🟩 CORE SERVICE: Search (see migrations/20260821c_add_search_infra.sql) --
// one shared `search_documents` registration table instead of per-module
// tsvector columns unioned by a central RPC, so this module never needs to
// be edited when a new content-producing module ships. Writes only happen
// through the SECURITY DEFINER RPCs below (no client INSERT/UPDATE policy
// on search_documents), same "no client INSERT" pattern already used by
// public.notify() for the notifications table.
export const searchRepository = {
    // 🟩 SECURITY: label includes the query string -- two different
    // searches must never collapse into one shared in-flight promise.
    searchAll: (query, limit = 20) => runQuery(`search.searchAll:${query}`, () =>
        supabase.rpc('search_all', { p_query: query, p_limit: limit })
    ),

    // 🟩 Called by a future module whenever one of its own records is
    // created/updated, to (re)register it as searchable content. `doc`:
    // { sourceType, sourceId, title, body, departmentId, ownerId, isPublic }.
    upsertDocument: (doc) => runMutation('search.upsertDocument', () =>
        supabase.rpc('upsert_search_document', {
            p_source_type: doc.sourceType,
            p_source_id: doc.sourceId,
            p_title: doc.title,
            p_body: doc.body ?? null,
            p_department_id: doc.departmentId ?? null,
            p_owner_id: doc.ownerId ?? null,
            p_is_public: doc.isPublic ?? true,
        })
    ),

    deleteDocument: (sourceType, sourceId) => runMutation('search.deleteDocument', () =>
        supabase.rpc('delete_search_document', { p_source_type: sourceType, p_source_id: sourceId })
    ),
};
