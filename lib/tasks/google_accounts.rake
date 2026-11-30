require "csv"

namespace :users do
  desc "Link existing staff accounts from verified email,google_uid CSV on standard input"
  task link_google_accounts: :environment do
    rows = CSV.parse($stdin.read, headers: true, skip_blanks: true)
    raise ArgumentError, "Expected CSV headers email,google_uid and at least one account." unless
      rows.headers == %w[email google_uid] && rows.any?

    User.transaction do
      rows.each_with_index do |row, index|
        email = row["email"].to_s.strip.downcase
        uid = row["google_uid"].to_s.strip
        raise ArgumentError, "Missing email or invalid Google ID on row #{index + 2}." if
          email.blank? || uid.empty? || uid.bytesize > 255 || row.size != 2

        user = User.lock.find_by(email: email)
        raise ArgumentError, "No existing staff account for row #{index + 2}." unless user
        next if user.google_uid == uid
        if user.google_uid.present? || User.exists?(google_uid: uid)
          raise ArgumentError, "Conflicting Google account binding on row #{index + 2}."
        end

        begin
          user.update!(google_uid: uid)
        rescue ActiveRecord::RecordNotUnique
          raise ArgumentError, "Conflicting Google account binding on row #{index + 2}.", cause: nil
        end
      end
    end
    puts "Verified #{rows.size} Google account binding(s)."
  end
end
