# Verificación en dos pasos (PRD-F7 §5, US-0709)
class AddTwoFactorToUsers < ActiveRecord::Migration[8.1]
  def change
    change_table :users, bulk: true do |t|
      # Cifrado con Active Record; sin otp_enabled_at, es una activación a medias
      t.string :otp_secret
      t.datetime :otp_enabled_at
      # El periodo de 30 s del último código aceptado: ninguno vale dos veces
      t.datetime :otp_last_used_at
      # SHA-256 de los códigos de recuperación sin usar
      t.string :otp_recovery_digests, array: true, null: false, default: []
    end
    add_check_constraint :users, "otp_enabled_at IS NULL OR otp_secret IS NOT NULL", name: "users_dos_pasos_con_secreto"
  end
end
