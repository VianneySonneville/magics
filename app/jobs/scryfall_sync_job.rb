class ScryfallSyncJob < ApplicationJob
  queue_as :default

  def perform(force = false)
    ScryfallSync.new(force: force).call
  end
end
