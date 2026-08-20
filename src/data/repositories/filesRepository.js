import { supabase } from '../../supabaseClient';
import { runQuery, runMutation } from './apiClient';

// 🟩 CORE SERVICE: File/Storage (see migrations/20260821d_add_files_core.sql)
// -- a new 'files' Storage bucket + shared metadata table, distinct from the
// 3 existing purpose-built buckets (loa_documents, task_submission,
// avatars), for future modules' generic attachments instead of each
// hand-rolling its own bucket/table the way those three did. Upload path
// convention: '{ownerId}/{uuid}.{ext}', same single-folder-level shape as
// the existing 'avatars' bucket, so storage.foldername(name)[1] is always
// the owner (enforced server-side by storage.objects RLS).
export const filesRepository = {
    listForOwner: (ownerId) => runQuery(`files.listForOwner:${ownerId}`, () =>
        supabase.from('files').select('*').eq('owner_id', ownerId).order('created_at', { ascending: false })
    ),

    listForResource: (resourceType, resourceId) => runQuery(`files.listForResource:${resourceType}:${resourceId}`, () =>
        supabase.from('files').select('*').eq('resource_type', resourceType).eq('resource_id', resourceId).order('created_at', { ascending: false })
    ),

    createMetadata: (patch) => runMutation('files.createMetadata', () =>
        supabase.from('files').insert([patch]).select().single()
    ),

    update: (id, patch) => runMutation('files.update', () =>
        supabase.from('files').update(patch).eq('id', id)
    ),

    remove: (id) => runMutation('files.remove', () =>
        supabase.from('files').delete().eq('id', id)
    ),

    // 🟩 Raw Storage upload -- callers are expected to also call
    // createMetadata() with the resulting `path` so the file is discoverable
    // via listForOwner/listForResource and covered by the `files` table's
    // own RLS (the bucket-level policy alone only gates the raw object).
    upload: (path, file) => runMutation('files.upload', () =>
        supabase.storage.from('files').upload(path, file)
    ),

    getSignedUrl: (path, expiresIn = 3600) => runQuery(`files.getSignedUrl:${path}`, () =>
        supabase.storage.from('files').createSignedUrl(path, expiresIn)
    ),
};
