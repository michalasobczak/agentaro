# SPEC 003: ordering, collapsing and archiving of groups, projects and conversations.
class AddOrganizationFields < ActiveRecord::Migration[8.1]
  def up
    add_column :groups, :position, :integer
    add_column :groups, :collapsed, :boolean, null: false, default: false
    add_column :groups, :archived_at, :datetime
    add_column :projects, :position, :integer
    add_column :projects, :collapsed, :boolean, null: false, default: false
    add_column :projects, :archived_at, :datetime
    add_column :conversations, :archived_at, :datetime

    # Positions follow the previous (alphabetical) order, so the layout does not change.
    select_rows("SELECT id FROM groups ORDER BY name, id").each_with_index do |(id), i|
      execute "UPDATE groups SET position = #{i + 1} WHERE id = #{id.to_i}"
    end
    select_rows("SELECT id, group_id FROM projects ORDER BY group_id, name, id")
      .group_by { |_id, group_id| group_id }
      .each_value do |rows|
        rows.each_with_index { |(id, _g), i| execute "UPDATE projects SET position = #{i + 1} WHERE id = #{id.to_i}" }
      end

    add_index :groups, :position
    add_index :projects, [:group_id, :position]
  end

  def down
    remove_index :projects, [:group_id, :position]
    remove_index :groups, :position
    remove_column :conversations, :archived_at
    %i[groups projects].each do |t|
      remove_column t, :archived_at
      remove_column t, :collapsed
      remove_column t, :position
    end
  end
end
