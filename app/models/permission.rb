# app/models/permission.rb
class Permission < ApplicationRecord
  has_many :user_permissions, dependent: :destroy
  has_many :users, through: :user_permissions

  validates :name, presence: true, uniqueness: true
  validate :keep_admin_identifier, on: :update

  private

  def keep_admin_identifier
    if will_save_change_to_name? && [name_in_database, name].include?("admin")
      errors.add(:name, "cannot change to or from the built-in admin role")
    end
  end
end
