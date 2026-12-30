# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Appointment do
  describe 'associations' do
    it { is_expected.to belong_to(:contact) }
  end

  describe 'validations' do
    it { is_expected.to validate_presence_of(:start_time) }
    it { is_expected.to validate_presence_of(:end_time) }

    context 'when end_time is before start_time' do
      let(:contact) { create(:contact) }
      let(:appointment) { build(:appointment, contact: contact, start_time: Time.zone.now, end_time: 1.hour.ago) }

      it 'is invalid' do
        expect(appointment).not_to be_valid
        expect(appointment.errors[:end_time]).to include('must be after start time')
      end
    end

    context 'when end_time is after start_time' do
      let(:contact) { create(:contact) }
      let(:appointment) { build(:appointment, contact: contact, start_time: Time.zone.now, end_time: 1.hour.from_now) }

      it 'is valid' do
        expect(appointment).to be_valid
      end
    end
  end

  describe '#within_owner_working_hours' do
    let(:account)      { create(:account) }
    let(:owner)        { create(:user, account: account, role: :agent) }
    let(:account_user) { owner.account_users.find_by!(account: account) }
    let(:monday_wh)    { account_user.working_hours.find_by!(day_of_week: 1) }
    let(:contact)      { create(:contact, account: account) }

    def build_appt(scheduled_at:)
      Appointment.new(
        account:          account,
        contact:          contact,
        owner_id:         owner.id,
        scheduled_at:     scheduled_at,
        appointment_type: 'phone_call',
        phone_number:     '+1234567890',
        status:           'scheduled'
      )
    end

    context 'sin working_hours configurados' do
      it 'no agrega error (skip graceful)' do
        appt = build_appt(scheduled_at: Time.zone.parse('2026-06-08 10:00:00 UTC'))
        appt.valid?
        expect(appt.errors[:scheduled_at]).to be_empty
      end
    end

    context 'con día cerrado (closed_all_day)' do
      before { monday_wh.update!(closed_all_day: true, open_hour: nil, open_minutes: nil, close_hour: nil, close_minutes: nil) }

      it 'agrega error con mensaje de día no laborable' do
        appt = build_appt(scheduled_at: Time.zone.parse('2026-06-08 10:00:00 UTC'))
        appt.valid?
        expect(appt.errors[:scheduled_at]).to include('the advisor does not work on this day')
      end
    end

    context 'con horario laboral 9-17' do
      # El account_user ya tiene working_hours por defecto (Lun-Vie 9-17)

      it 'es válido a las 10:00' do
        appt = build_appt(scheduled_at: Time.zone.parse('2026-06-08 10:00:00 UTC'))
        appt.valid?
        expect(appt.errors[:scheduled_at]).to be_empty
      end

      it 'agrega error fuera de horario (08:00)' do
        appt = build_appt(scheduled_at: Time.zone.parse('2026-06-08 08:00:00 UTC'))
        appt.valid?
        expect(appt.errors[:scheduled_at]).to include('the appointment time is outside the advisor working hours')
      end

      context 'con schedule_block de 12:00 a 13:00' do
        before do
          create(:schedule_block, account_user: account_user, day_of_week: 1,
                                  start_hour: 12, start_minutes: 0,
                                  end_hour: 13, end_minutes: 0)
        end

        it 'agrega error cuando la cita cae dentro del bloque (12:30)' do
          appt = build_appt(scheduled_at: Time.zone.parse('2026-06-08 12:30:00 UTC'))
          appt.valid?
          expect(appt.errors[:scheduled_at]).to include('the advisor is not available at this time')
        end

        it 'es válido a las 13:00 (justo al terminar el bloque)' do
          appt = build_appt(scheduled_at: Time.zone.parse('2026-06-08 13:00:00 UTC'))
          appt.valid?
          expect(appt.errors[:scheduled_at]).to be_empty
        end
      end
    end
  end

  describe 'traslape y horario del asesor en citas de un Agent Bot' do
    let(:account) { create(:account) }
    let(:owner)   { create(:user, account: account, role: :agent) }
    let(:contact) { create(:contact, account: account) }
    let(:at)      { Time.zone.parse('2026-06-08 10:00:00 UTC') }

    def build_bot_appt(scheduled_at:, attributes: { 'source' => 'nauto_agents' }, status: 'scheduled')
      Appointment.new(
        account: account, contact: contact, owner_id: owner.id, scheduled_at: scheduled_at,
        appointment_type: 'phone_call', phone_number: '+1234567890', status: status,
        additional_attributes: attributes
      ).tap { |appt| appt.skip_advisor_validations = true }
    end

    before { build_bot_appt(scheduled_at: at).save! }

    it 'sin enforce_advisor_checks no valida traslape (comportamiento de Tu Imagen Dental)' do
      expect(build_bot_appt(scheduled_at: at)).to be_valid
    end

    it 'sin enforce_advisor_checks no valida el horario del asesor' do
      expect(build_bot_appt(scheduled_at: Time.zone.parse('2026-06-08 03:00:00 UTC'))).to be_valid
    end

    context 'con enforce_advisor_checks' do
      let(:enforced) { { 'source' => 'nauto_agents', 'enforce_advisor_checks' => true } }

      it 'rechaza el traslape con otra cita del mismo asesor' do
        appt = build_bot_appt(scheduled_at: at, attributes: enforced)
        expect(appt).not_to be_valid
        expect(appt.errors[:scheduled_at]).to include('the advisor already has an appointment scheduled at this time')
      end

      it 'rechaza fuera del horario del asesor' do
        appt = build_bot_appt(scheduled_at: Time.zone.parse('2026-06-08 03:00:00 UTC'), attributes: enforced)
        expect(appt).not_to be_valid
        expect(appt.errors[:scheduled_at]).to include('the appointment time is outside the advisor working hours')
      end

      it 'acepta otra hora libre dentro del horario' do
        expect(build_bot_appt(scheduled_at: at + 2.hours, attributes: enforced)).to be_valid
      end

      context 'con una cita de 12:00 a 12:30' do
        let(:noon) { at + 2.hours }

        before { build_bot_appt(scheduled_at: noon).tap { |appt| appt.ended_at = noon + 30.minutes }.save! }

        def appt_between(from, to)
          build_bot_appt(scheduled_at: from, attributes: enforced).tap { |appt| appt.ended_at = to }
        end

        it 'acepta la que empieza justo cuando termina la otra' do
          expect(appt_between(noon + 30.minutes, noon + 60.minutes)).to be_valid
        end

        it 'acepta la que termina justo cuando empieza la otra' do
          expect(appt_between(noon - 30.minutes, noon)).to be_valid
        end

        it 'rechaza la que se encima en parte' do
          expect(appt_between(noon + 15.minutes, noon + 45.minutes)).not_to be_valid
          expect(appt_between(noon - 15.minutes, noon + 15.minutes)).not_to be_valid
        end

        it 'rechaza una sin hora de fin a la misma hora o dentro de la otra' do
          expect(build_bot_appt(scheduled_at: noon, attributes: enforced)).not_to be_valid
          expect(build_bot_appt(scheduled_at: noon + 15.minutes, attributes: enforced)).not_to be_valid
        end
      end

      it 'no revalida al cancelar' do
        expect(build_bot_appt(scheduled_at: at, attributes: enforced, status: 'cancelled')).to be_valid
      end
    end
  end

  describe 'callbacks' do
    describe 'access_token generation' do
      let(:contact) { create(:contact) }

      it 'generates access_token before create' do
        appointment = build(:appointment, contact: contact)
        expect(appointment.access_token).to be_nil

        appointment.save!
        expect(appointment.access_token).to be_present
        expect(appointment.access_token).to be_a(String)
      end

      it 'generates unique access_token for each appointment' do
        appointment1 = create(:appointment, contact: contact)
        appointment2 = create(:appointment, contact: contact)

        expect(appointment1.access_token).to be_present
        expect(appointment2.access_token).to be_present
        expect(appointment1.access_token).not_to eq(appointment2.access_token)
      end
    end
  end
end
