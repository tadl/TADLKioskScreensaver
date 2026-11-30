# TADL Kiosk Screensaver
<table><tr>
  <td valign="top">
    A Rails application to manage and serve full‑screen slideshows on library kiosks. Allows uploading 1920×1080 images, scheduling display durations, and assigning slides to individual kiosks via an admin interface.
  </td><td valign="top" width="200">
    <img src="https://raw.githubusercontent.com/tadl/TADLKioskScreensaver/main/app/assets/images/mascot-kio.png" alt="Kiosk Screensaver Mascot" width="200" />
  </td>
</tr></table>

## Key Features

* **Slide Management**: Upload 1920×1080 images, set display duration, optional start/end dates.
* **Kiosk Assignment**: Assign slides to one or more kiosks.
* **User Permissions**: Granular access control with CanCanCan and user/group permissions.
* **Admin UI**: Custom Tailwind interface for content, host inventory, staff access, reporting, and exports.
* **Kiosk Health**: Authenticated heartbeat reporting for browser and WireGuard management status.
* **Image Storage**: ActiveStorage for uploads; local disk in development, mounted storage in production.

## Technology Stack

* Ruby 3.4.12, Rails 8.1
* PostgreSQL
* Tailwind CSS 4, ERB, Turbo, and Stimulus
* CanCanCan
* ActiveStorage
* Importmap & Hotwire (Turbo)
* dotenv (development)
* Dokku / Heroku deployment

## Getting Started

### Prerequisites

* Ruby 3.4.12
* PostgreSQL
* Bundler 2.6.9
* ImageMagick (slide image processing and admin thumbnails)

### Setup (Development)

1. **Clone repository**

   ```bash
   git clone https://github.com/tadl/TADLKioskScreensaver.git
   cd TADLKioskScreensaver
   ```

2. **Install gems**

   ```bash
   bundle install
   ```

3. **Environment variables**

   * Copy `.env.example` to `.env` and configure Google OAuth, `KIOSK_API_PSK`, `LOCATION_DATA_URL`, and any database overrides.
   * Uses [dotenv](https://github.com/bkeepers/dotenv) to load `.env` in development.

4. **Database setup**

   ```bash
   bin/rails db:prepare
   ```

5. **Start server**

   ```bash
   bin/dev
   ```

6. **Access admin**
   Navigate to `http://localhost:3000/admin` and sign in via configured OAuth.

## Configuration

### Development

* Environment variables live in `.env` (loaded via dotenv).
* ActiveStorage uses local disk (in `storage/`).
* Kiosk heartbeat and log clients authenticate with the `X-Kiosk-Key` header using `KIOSK_API_PSK`.
* Global fallback slides are managed by administrators because they can appear on any kiosk.
* Deleting a host clears its live statuses but preserves historical usage sessions.
* Administrators can view diagnostics for every host. To share a host’s heartbeat and logs with scoped staff, select its kiosk under **Hosts → Edit → Diagnostics access**. Existing hosts start with administrator-only diagnostics. This assignment can be made centrally while the kiosk is running.

New browser log entries omit URL query strings and fragments. Diagnostics apply the same redaction to older events. Previously stored raw events expire on the configured retention schedule.

### Initial administrator

After the administrator has signed in once with Google, bootstrap the account from a Rails console or runner:

```bash
bin/rails runner 'User.find_by!(email: "you@example.com").update!(admin: true)'
```

Production deployments must mount `storage/` persistently so uploaded slides survive container replacement.

### Linking existing Google accounts on upgrade

Staff sign-in uses the Google account's permanent identifier. Existing sessions continue to work, and each existing staff account needs a one-time binding before its next Google sign-in. New accounts receive their binding and initial staff role at first sign-in.

1. From a trusted Workspace directory, verify that the current person is the original owner of each existing app account and obtain their Google user ID. Include the bootstrap administrator. Omit departed staff and reassigned addresses from this import for separate account review. [Workspace Directory user lookup](https://developers.google.com/workspace/admin/directory/reference/rest/v1/users/get)
2. Prepare a private CSV outside the repository, with the header `email,google_uid`. Use each person's existing app email and verified Google user ID. Keep IDs as text so spreadsheet software preserves every digit.
3. After the migration adds `users.google_uid`, run the following from the release containing the new task, connected to the intended database. To keep sign-in available throughout deployment, import during the release step before switching web traffic.

   ```sh
   bin/rails users:link_google_accounts < /private/path/staff-google-ids.csv
   ```

The import is transactional and safe to repeat. Conflicting bindings and unknown addresses report the CSV row for correction. On a later email change within the staff domain, the same Google identity keeps its existing permissions.

## Contributing

The custom Tailwind admin is implemented on `codex/tailwind-admin-refactor`.
See the [local testing guide](docs/admin-local-testing.md) for setup and review
workflows, and the [admin refactor plan](docs/admin-refactor-plan.md) for the
functionality inventory and implementation decisions.

Run `bin/rails test` and `bin/rails test:system` before submitting changes.
The browser tests require Google Chrome and run headlessly. CI also checks
asset compilation, eager loading, Brakeman, and the Ruby advisory database.

Dependabot checks gems and GitHub Actions weekly. Review vendored JavaScript
separately; the admin serves Chart.js locally, with its version, license, and
checksum recorded in [vendor/javascript](vendor/javascript/README.md).

1. Fork the repo
2. Create a feature branch
3. Submit a pull request

---

*This application powers digital signage for library kiosks. Adjust configurations as needed per environment.*
