-- +goose Up

CREATE TRIGGER confirm_captain_pay_custody AFTER INSERT ON finance.cod_custody FOR EACH ROW EXECUTE FUNCTION finance.confirm_captain_pay_custody();

CREATE TRIGGER immutable_agreement_activation BEFORE DELETE OR UPDATE ON finance.agreement_activations FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER immutable_agreement_consent BEFORE DELETE OR UPDATE ON finance.agreement_consents FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER immutable_agreement_review BEFORE DELETE OR UPDATE ON finance.agreement_reviews FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER immutable_agreement_version BEFORE DELETE OR UPDATE ON finance.store_agreement_versions FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER immutable_order_payment_attempt BEFORE DELETE OR UPDATE ON finance.order_payment_attempts FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER immutable_order_tender BEFORE DELETE OR UPDATE ON finance.order_tenders FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER immutable_order_tender_split BEFORE DELETE OR UPDATE ON finance.order_tender_splits FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER immutable_store_commission_policy_receipt BEFORE DELETE OR UPDATE ON finance.store_commission_policy_receipts FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER immutable_wallet_change_decision BEFORE DELETE OR UPDATE ON finance.synthetic_wallet_change_decisions FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER immutable_wallet_change_request BEFORE DELETE OR UPDATE ON finance.synthetic_wallet_change_requests FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER immutable_wallet_change_version BEFORE DELETE OR UPDATE ON finance.synthetic_customer_wallet_versions FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_captain_earnings BEFORE DELETE OR UPDATE ON finance.synthetic_captain_earnings FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER preserve_captain_pay_assignment BEFORE DELETE OR UPDATE ON finance.synthetic_captain_pay_assignments FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER preserve_captain_pay_cutover BEFORE DELETE OR UPDATE ON finance.captain_pay_cutover FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER preserve_captain_pay_policy BEFORE DELETE OR UPDATE ON finance.synthetic_captain_pay_policies FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER preserve_captain_payout BEFORE DELETE OR UPDATE ON finance.synthetic_captain_payouts FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_captain_payout_cancellation BEFORE DELETE OR UPDATE ON finance.synthetic_captain_payout_cancellations FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_captain_wallet_binding BEFORE DELETE OR UPDATE ON finance.synthetic_captain_wallet_bindings FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_captain_wallet_decision BEFORE DELETE OR UPDATE ON finance.synthetic_captain_wallet_change_decisions FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_captain_wallet_request BEFORE DELETE OR UPDATE ON finance.synthetic_captain_wallet_change_requests FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_captain_wallet_version BEFORE DELETE OR UPDATE ON finance.synthetic_captain_wallet_versions FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_cod_source_allocation BEFORE DELETE OR UPDATE ON finance.cod_source_allocations FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER preserve_customer_wallet_owner BEFORE DELETE OR UPDATE ON finance.synthetic_customer_wallet_bindings FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_inspected_wallet_refund BEFORE DELETE OR UPDATE ON finance.inspected_wallet_refunds FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER preserve_legacy_captain_pay_resolution BEFORE DELETE OR UPDATE ON finance.legacy_captain_pay_resolutions FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER preserve_merchant_wallet_binding BEFORE DELETE OR UPDATE ON finance.synthetic_merchant_wallet_bindings FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_merchant_wallet_decision BEFORE DELETE OR UPDATE ON finance.synthetic_merchant_wallet_change_decisions FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_merchant_wallet_request BEFORE DELETE OR UPDATE ON finance.synthetic_merchant_wallet_change_requests FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_merchant_wallet_version BEFORE DELETE OR UPDATE ON finance.synthetic_merchant_wallet_versions FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_partial_inspected_wallet_refund BEFORE DELETE OR UPDATE ON finance.partial_inspected_wallet_refunds FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER preserve_payout_identity BEFORE DELETE OR UPDATE ON finance.synthetic_payout_identities FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_synthetic_payout BEFORE DELETE OR UPDATE ON finance.synthetic_merchant_payouts FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_synthetic_payout_cancellation BEFORE DELETE OR UPDATE ON finance.synthetic_merchant_payout_cancellations FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_synthetic_payout_result BEFORE DELETE OR UPDATE ON finance.synthetic_payout_results FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_synthetic_payout_review BEFORE DELETE OR UPDATE ON finance.synthetic_payout_reviews FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_synthetic_proof_id BEFORE DELETE OR UPDATE ON finance.synthetic_wallet_proof_ids FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_synthetic_request_id BEFORE DELETE OR UPDATE ON finance.synthetic_wallet_request_ids FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_synthetic_wallet_owner BEFORE DELETE OR UPDATE ON finance.synthetic_wallet_owners FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER register_captain_payout BEFORE INSERT ON finance.synthetic_captain_payouts FOR EACH ROW EXECUTE FUNCTION finance.register_payout_identity('captain');

CREATE TRIGGER register_captain_payout_cancel BEFORE INSERT ON finance.synthetic_captain_payout_cancellations FOR EACH ROW EXECUTE FUNCTION finance.register_payout_identity('captain');

CREATE TRIGGER register_captain_wallet_owner BEFORE INSERT ON finance.synthetic_captain_wallet_bindings FOR EACH ROW EXECUTE FUNCTION finance.register_synthetic_wallet_owner('captain');

CREATE TRIGGER register_captain_wallet_proof BEFORE INSERT ON finance.synthetic_captain_wallet_change_decisions FOR EACH ROW EXECUTE FUNCTION finance.register_synthetic_wallet_proof();

CREATE TRIGGER register_captain_wallet_request BEFORE INSERT ON finance.synthetic_captain_wallet_change_requests FOR EACH ROW EXECUTE FUNCTION finance.register_captain_wallet_request();

CREATE TRIGGER register_customer_wallet_owner BEFORE INSERT ON finance.synthetic_customer_wallet_bindings FOR EACH ROW EXECUTE FUNCTION finance.register_synthetic_wallet_owner('customer');

CREATE TRIGGER register_customer_wallet_proof BEFORE INSERT ON finance.synthetic_wallet_change_decisions FOR EACH ROW EXECUTE FUNCTION finance.register_synthetic_wallet_proof();

CREATE TRIGGER register_customer_wallet_request BEFORE INSERT ON finance.synthetic_wallet_change_requests FOR EACH ROW EXECUTE FUNCTION finance.register_synthetic_wallet_request('customer');

CREATE TRIGGER register_merchant_payout BEFORE INSERT ON finance.synthetic_merchant_payouts FOR EACH ROW EXECUTE FUNCTION finance.register_payout_identity('merchant');

CREATE TRIGGER register_merchant_payout_cancel BEFORE INSERT ON finance.synthetic_merchant_payout_cancellations FOR EACH ROW EXECUTE FUNCTION finance.register_payout_identity('merchant');

CREATE TRIGGER register_merchant_wallet_owner BEFORE INSERT ON finance.synthetic_merchant_wallet_bindings FOR EACH ROW EXECUTE FUNCTION finance.register_synthetic_wallet_owner('merchant');

CREATE TRIGGER register_merchant_wallet_proof BEFORE INSERT ON finance.synthetic_merchant_wallet_change_decisions FOR EACH ROW EXECUTE FUNCTION finance.register_synthetic_wallet_proof();

CREATE TRIGGER register_merchant_wallet_request BEFORE INSERT ON finance.synthetic_merchant_wallet_change_requests FOR EACH ROW EXECUTE FUNCTION finance.register_synthetic_wallet_request('merchant');

CREATE TRIGGER track_captain_coverage_total AFTER INSERT OR DELETE OR UPDATE ON finance.accounts FOR EACH ROW EXECUTE FUNCTION finance.track_captain_coverage_total();

CREATE TRIGGER zz_check_captain_wallet_proof_freshness BEFORE INSERT ON finance.synthetic_captain_wallet_change_decisions FOR EACH ROW EXECUTE FUNCTION finance.check_synthetic_wallet_proof_freshness();

CREATE TRIGGER zz_check_customer_wallet_proof_freshness BEFORE INSERT ON finance.synthetic_wallet_change_decisions FOR EACH ROW EXECUTE FUNCTION finance.check_synthetic_wallet_proof_freshness();

CREATE TRIGGER zz_check_merchant_wallet_proof_freshness BEFORE INSERT ON finance.synthetic_merchant_wallet_change_decisions FOR EACH ROW EXECUTE FUNCTION finance.check_synthetic_wallet_proof_freshness();
