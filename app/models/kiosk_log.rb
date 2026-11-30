# frozen_string_literal: true

class KioskLog < ApplicationRecord
  URL_FIELDS = %w[tab_url href source].freeze

  URL_IN_TEXT = %r{
    (?: \b[a-z][a-z0-9+.-]*:// | (?<![\w/])(?:/|\.\.?/) | \bdata:(?=[^\s,]*,) )
    [^\s<>"']+
  }ix

  # Both new ingestion and display of historical browser events use the same rules.
  def self.diagnostic_url(value)
    return unless value.is_a?(String)
    return "[redacted]" if value.match?(/\A(?:data|javascript):/i)

    value.partition(/[?#]/).first.sub(%r{\A((?:[a-z][a-z0-9+.-]*:)?//)[^/]*@}i, '\1')
  end

  def self.diagnostic_text(value)
    return unless value.is_a?(String)

    value.gsub(URL_IN_TEXT) { |url| diagnostic_url(url) }
  end

  validates :kiosk_id, :occurred_at, presence: true
end
