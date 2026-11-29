# Decyzja wlasciciela (2026-11-29): Claude CLI ma miec pelne uprawnienia (np. WebFetch,
# dowolne komendy) bez pytania. Zmienia decyzje 1 z SPEC 002 - zob. SPEC 005.
class FullPermissionsByDefault < ActiveRecord::Migration[8.1]
  def up
    change_column_default :projects, :permission_mode, from: "acceptEdits", to: "bypassPermissions"
    execute "UPDATE projects SET permission_mode = 'bypassPermissions'"
  end

  def down
    change_column_default :projects, :permission_mode, from: "bypassPermissions", to: "acceptEdits"
  end
end
