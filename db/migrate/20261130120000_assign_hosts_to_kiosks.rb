class AssignHostsToKiosks < ActiveRecord::Migration[8.1]
  def change
    add_reference :hosts, :kiosk, null: true, foreign_key: { on_delete: :nullify }
  end
end
