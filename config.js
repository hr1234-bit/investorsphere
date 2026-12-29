/* Public website settings. The publishable key is meant to be public; database rules control access.
   Never put a secret or service_role key in this file. */
const CONFIG = { url: 'https://bsoaloauygopafbqjxrw.supabase.co', key: 'sb_publishable_yIXmb9Tdzvn50fvr9pwO5Q_Y9W3aSi6' };
/* Typing /admin after any page address opens the admin portal. */
{const go=()=>{if(/^#(.*\/)?admin\/?$/i.test(location.hash))location.replace('admin')};addEventListener('hashchange',go);go()}
