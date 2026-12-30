-- +goose Up
CREATE TRIGGER create_review_photo_subject AFTER INSERT ON discovery.store_reviews
 FOR EACH ROW EXECUTE FUNCTION discovery.create_review_photo_subject();
CREATE TRIGGER create_review_photo_subject AFTER INSERT ON discovery.product_ratings
 FOR EACH ROW EXECUTE FUNCTION discovery.create_review_photo_subject();
CREATE TRIGGER clean_product_review_photo AFTER UPDATE ON discovery.product_ratings
 FOR EACH ROW EXECUTE FUNCTION discovery.clean_product_review_photo();
