# Kolejka :async trzyma joby w pamieci procesu. Po restarcie serwera komunikaty
# w stanie "pending" nie maja juz joba - oznaczamy je jako przerwane (SPEC 002, ryzyka).
# Wiadomosci z kolejki ("queued") wracaja do "ok": prompt nastepnej tury zbiera
# wszystkie wiadomosci uzytkownika od ostatniej odpowiedzi modelu, wiec nie zgina.
Rails.application.config.after_initialize do
  next unless defined?(Rails::Server)
  begin
    Message.pending.update_all(status: "error",
                               content: "Przerwane: serwer został zrestartowany w trakcie odpowiedzi.")
    Message.where(status: "queued").update_all(status: "ok")
  rescue ActiveRecord::ActiveRecordError
    # baza jeszcze nie zmigrowana - nic do sprzatania
  end
end
