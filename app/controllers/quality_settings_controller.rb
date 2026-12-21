# Objectifs qualité (Bon du 1er coup VALO et TRI, délai avant le rouge) et réglages de la
# productivité (cible, horaires payés, pause, temps de gamme par catégorie) — admins.
class QualitySettingsController < ApplicationController
  def update
    authorize :page, :dashboard?
    setting = QualitySetting.current
    QualitySetting.transaction do
      setting.update!(setting_params)
      gamme_params.each { |id, minutes| Category.for_toys.find(id).update!(gamme_minutes: minutes.to_s.tr(",", ".").presence) }
    end
    redirect_back fallback_location: dashboard_path, notice: "Réglages enregistrés.", status: :see_other
  rescue ActiveRecord::RecordInvalid => e
    redirect_back fallback_location: dashboard_path, alert: e.record.errors.full_messages.to_sentence, status: :see_other
  end

  private

  def setting_params
    params.fetch(:quality_setting, {}).permit(:target_valo, :target_tri, :red_after_days, :min_sample, :nc_slots,
                                              :target_saturation, :break_minutes, :rework_percent, :discard_minutes,
                                              *QualitySetting::TIMES.map { |name| "#{name}_time" })
  end

  # Temps de gamme par catégorie : { "id de catégorie" => "minutes" }.
  def gamme_params = params.fetch(:gammes, {}).permit(*Category.for_toys.ids.map(&:to_s)).to_h
end
