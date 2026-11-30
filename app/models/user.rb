# app/models/user.rb
class User < ApplicationRecord
  class GoogleAccountConflict < StandardError; end

  def self.from_omniauth(auth)
    return unless auth&.provider == "google_oauth2" && auth.info && auth.uid.present?

    email = auth.info.email.to_s.downcase
    return unless email.end_with?("@#{GOOGLE_DOMAIN}")

    profile = { email: email, name: auth.info.name, image_url: auth.info.image }
    user = find_or_create_by!(google_uid: auth.uid) do |new_user|
      new_user.assign_attributes(profile)
    end
    user.update!(profile) unless user.previously_new_record?
    user
  rescue ActiveRecord::RecordNotFound, ActiveRecord::RecordNotUnique
    # The email can already belong to a legacy account or a different subject.
    # Only an operator can establish a legacy binding.
    raise GoogleAccountConflict, "This staff account needs an administrator to verify its Google identity.", cause: nil
  end

  def full_name
    name
  end

  # ——————————————————————————————————————————
  # associations for permissions
  has_many :user_permissions, dependent: :destroy
  has_many :kiosk_groups, through: :user_permissions
  has_many :kiosks, through: :user_permissions
  has_many :permissions, through: :user_permissions

  after_create :auto_provision_default_permission

  # admin? comes for free if you have a boolean `admin` column
  # but override can? so admins always have every ability:
  def can?(perm_name)
    return true if admin?
    permissions.exists?(name: perm_name.to_s)
  end

  def accessible_kiosks
    return Kiosk.all if admin? || can?("manage_kioskgroups") || can?("manage_kiosks")

    Kiosk.where(id: accessible_kiosk_ids)
  end

  def accessible_kiosk_ids
    return Kiosk.ids if admin? || can?("manage_kioskgroups") || can?("manage_kiosks")

    direct_ids = user_permissions.joins(:kiosks).pluck("kiosks.id")
    group_ids = kiosk_group_ids
    group_kiosk_ids = group_ids.any? ? Kiosk.where(kiosk_group_id: group_ids).pluck(:id) : []

    (direct_ids + group_kiosk_ids).uniq
  end

  def accessible_kiosk_group_ids
    return KioskGroup.ids if admin? || can?("manage_kioskgroups") || can?("manage_kiosks")

    kiosk_group_ids_from_kiosks = Kiosk.where(id: accessible_kiosk_ids).pluck(:kiosk_group_id)
    (kiosk_group_ids + kiosk_group_ids_from_kiosks).compact.uniq
  end

  def readable_slide_ids
    return Slide.ids if admin?
    return [] unless can?("manage_slides")

    Slide.joins(:kiosks)
      .where(kiosks: { id: accessible_kiosk_ids })
      .distinct
      .pluck(:id)
  end

  def editable_slide_ids
    return Slide.ids if admin?
    return [] unless can?("manage_slides")

    allowed_kiosk_ids = accessible_kiosk_ids
    return [] if allowed_kiosk_ids.empty?

    inaccessible_slide_ids = Slide.joins(:kiosks)
      .where.not(kiosks: { id: allowed_kiosk_ids })
      .select(:id)

    Slide.joins(:kiosks)
      .where(fallback: false)
      .where(kiosks: { id: allowed_kiosk_ids })
      .where.not(id: inaccessible_slide_ids)
      .distinct
      .pluck(:id)
  end

  private

  def auto_provision_default_permission
    user_permissions.create!(permission: Permission.find_or_create_by!(name: "staff"))
  end
end
