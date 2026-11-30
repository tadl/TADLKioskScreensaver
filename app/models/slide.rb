# app/models/slide.rb
# frozen_string_literal: true

class Slide < ApplicationRecord
  has_and_belongs_to_many :kiosks
  has_one_attached :image

  PLAYER_IMAGE_TYPES = {
    jpeg: "image/jpeg", png: "image/png", gif: "image/gif", webp: "image/webp",
    avif: "image/avif", bmp: "image/bmp", ico: "image/vnd.microsoft.icon"
  }.freeze

  # Defaults
  before_validation :set_default_title
  before_validation :set_default_display_seconds
  before_validation :set_default_start_date, on: :create

  # Core validations
  validates :title, presence: true
  validates :display_seconds, numericality: { only_integer: true, greater_than: 0 }
  validate  :image_must_be_attached
  validate  :start_date_before_end_date
  validate  :fallback_must_be_admin_managed
  validate  :image_must_be_exactly_1080p, if: -> { image.attached? }

  scope :fallbacks, -> { where(fallback: true) }
  scope :with_image, -> { joins(:image_attachment) }
  scope :with_valid_dimensions, -> {
    joins(image_attachment: :blob)
      .where("(active_storage_blobs.metadata::json->>'width') = '1920'")
      .where("(active_storage_blobs.metadata::json->>'height') = '1080'")
  }
  scope :active_on, ->(date) {
    where("start_date IS NULL OR start_date <= ?", date)
      .where("end_date IS NULL OR end_date >= ?", date)
  }

  def self.screensaver_payload(slides, base_url)
    slides.filter_map do |slide|
      next unless slide.image.attached?

      {
        url: Rails.application.routes.url_helpers.rails_blob_url(slide.image, host: base_url),
        duration: slide.display_seconds,
        title: slide.title
      }
    end
  end

  # ——————————————————————————————————————————
  # Helpers

  def valid_dimensions?
    w, h = read_dimensions_now
    w == 1920 && h == 1080
  rescue
    false
  end

  def display_label
    if title.present?
      title
    elsif image.attached?
      image.filename.base
    else
      "Slide ##{id}"
    end
  end
  def to_s = display_label

  def image_metadata
    return {} unless image.attached?
    read_dimensions_now unless image.blob.metadata["width"] && image.blob.metadata["height"]
    image.blob.metadata.slice("width", "height", "content_type")
  rescue
    {}
  end

  def kiosk_ids=(incoming_ids)
    submitted = Array(incoming_ids).reject(&:blank?).map(&:to_i)

    u = Current.user
    allowed =
      if u&.admin? || u&.can?('manage_kioskgroups') || u&.can?('manage_kiosks')
        Kiosk.pluck(:id)
      elsif u
        u.accessible_kiosk_ids
      else
        Kiosk.pluck(:id)
      end

    hidden = self.kiosk_ids - allowed
    super((submitted & allowed) | hidden)
  end

  private

  def fallback_must_be_admin_managed
    return if Current.user.nil? || Current.user.admin?
    return unless fallback? || will_save_change_to_fallback?

    errors.add(:fallback, "can only be managed by an admin")
  end

  def image_must_be_attached
    return if image.attached?

    errors.add(:image, "must be attached")
  end

  def image_must_be_exactly_1080p
    w, h = read_dimensions_now

    if w.nil? || h.nil?
      errors.add(:image, "must be a readable image supported by the kiosk browser")
      return
    end

    unless w == 1920 && h == 1080
      errors.add(:image, "must be exactly 1920×1080 (got #{w}×#{h})")
    end
  rescue => e
    Rails.logger.warn("[ImageDimensions] #{e.class}: #{e.message}")
    errors.add(:image, "must be a readable image supported by the kiosk browser")
  end

  def read_dimensions_now
    blob = image.blob
    change = attachment_changes["image"]
    # Previously published images retain their existing metadata on ordinary edits.
    if !change && blob.metadata["width"] && blob.metadata["height"]
      return blob.metadata.values_at("width", "height")
    end

    dimensions = with_image_path(change&.attachable, blob) do |path|
      info = FastImage.new(path)
      next info.size || MiniMagick::Image.new(path).dimensions unless change

      content_type = PLAYER_IMAGE_TYPES[info.type]
      next unless content_type
      next unless (size = info.size)
      next size unless size == [1920, 1080]

      # Reading the pixel signature forces a decode. Headers alone can survive
      # a truncated upload. Select the first frame for animated images.
      MiniMagick.identify do |command|
        command.format "%#"
        command << "#{path}[0]"
      end
      blob.content_type = content_type
      size
    end
    if dimensions
      blob.metadata = blob.metadata.merge("width" => dimensions.first, "height" => dimensions.last)
      blob.save! if blob.persisted? && blob.changed?
    end
    dimensions
  end

  def with_image_path(attachable, blob, &block)
    return yield attachable.tempfile.path if attachable.respond_to?(:tempfile)

    case attachable
    when File, Pathname
      yield attachable.to_path
    when Hash
      io = attachable.fetch(:io)
      return yield io.path if io.respond_to?(:path)

      Tempfile.create("slide-image") do |file|
        io.rewind
        IO.copy_stream(io, file)
        file.flush
        yield file.path
      ensure
        io.rewind
      end
    else
      # Existing blobs, including direct-upload signed IDs, are in storage.
      blob.open { |file| block.call(file.path) }
    end
  end

  # Defaults
  def set_default_title
    return if title.present? || !image.attached?
    self.title = image.filename.base
  end

  def set_default_display_seconds
    self.display_seconds = 10 if display_seconds.blank?
  end

  def set_default_start_date
    self.start_date ||= Time.zone.today
  end

  def start_date_before_end_date
    return if start_date.blank? || end_date.blank?
    errors.add(:end_date, "must be on or after the start date") if end_date < start_date
  end
end
