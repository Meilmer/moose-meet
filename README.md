# Moose Meet

Find a time that works in person, remotely or both. Each poll has its own link, and nobody needs an account.

## Set up

1. **Database:** in Supabase, open your project, go to **SQL Editor**, paste everything from `setup.sql` and press **Run**.
2. **Connect it:** in Supabase, go to **Project Settings > API Keys**. Put the project URL and the **publishable** key in `config.js`. Never put the secret or `service_role` key in this repository.
3. **Publish:** in this repository, go to **Settings > Pages**, choose **Deploy from a branch**, then `main` and `/ (root)`.

## Files

- `index.html`: the whole site
- `config.js`: the Supabase project URL and publishable key
- `setup.sql`: the database tables, rules and functions
- `icon.svg`: the browser tab icon
- `preview.png`: the picture shown when a link is shared

## Good to know

- Anyone with a poll's link can see its answers.
- Only the browser that created a poll can edit it or remove people.
- Free Supabase projects pause after about a week without activity. The **Keep database awake** task in the Actions tab visits it twice a week to prevent that. If it ever pauses anyway, resume it from the Supabase dashboard.
