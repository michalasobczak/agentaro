# Kolejka :async trzyma joby w pamieci procesu. Po restarcie serwera komunikaty
# w stanie "pending" nie maja juz joba - oznaczamy je jako przerwane (SPEC 002, ryzyka).
Rails.application.config.after_initialize do
  next unless defined?(Rails::Server)
  begin
    Message.pending.update_all(status: "error",
                               content: "Przerwane: serwer został zrestartowany w trakcie odpowiedzi.")
  rescue ActiveRecord::ActiveRecordError
    # baza jeszcze nie zmigrowana - nic do sprzatania
  end
end
