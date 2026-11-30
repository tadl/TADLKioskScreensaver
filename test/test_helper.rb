ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require "rake"

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    def build_slide_with_image(attributes = {})
      Slide.new(attributes).tap do |slide|
        blob = File.open(file_fixture("slide.png")) do |io|
          ActiveStorage::Blob.create_and_upload!(io: io,
            filename: "#{attributes.fetch(:title, 'slide').parameterize}.png",
            content_type: "image/png")
        end
        slide.image.attach(blob)
      end
    end

    def create_slide_with_image!(attributes = {})
      build_slide_with_image(attributes).tap(&:save!)
    end

    def load_rake_task(task_name, file_name)
      Rake::Task.define_task(:environment) unless Rake::Task.task_defined?(:environment)
      Rake.application.rake_require("tasks/#{file_name}", [Rails.root.join("lib").to_s])
      Rake::Task[task_name].reenable
    end
  end
end
