from collections import Counter
from pathlib import Path
import tempfile
import unittest

from postman_evidence import case_operations, contract_operations, expected_cases, verify_evidence


class PostmanEvidenceTests(unittest.TestCase):
    def setUp(self):
        self.cases = {"one": Counter(["status", "payload"]),
                      "two": Counter(["status", "payload"])}
        self.output = """Root one
  Pass  status
  Pass  payload
Root two
  Pass  status
  Pass  payload
| iterations | 1 | 0 |
| requests | 2 | 0 |
| test-scripts | 2 | 0 |
| assertions | 4 | 0 |
"""

    def test_all_named_cases(self):
        self.assertEqual(verify_evidence(self.output, self.cases), (2, 4))

    def test_color_sequences(self):
        self.assertEqual(verify_evidence(self.output.replace("Pass", "\x1b[32mPass\x1b[0m"), self.cases), (2, 4))

    def test_equal_count_wrong_assertion(self):
        with self.assertRaises(ValueError):
            verify_evidence(self.output.replace("Pass  payload", "Pass  status", 1), self.cases)

    def test_equal_count_wrong_case(self):
        with self.assertRaises(ValueError):
            verify_evidence(self.output.replace("Root two", "Root one"), self.cases)

    def test_missing_case(self):
        with self.assertRaises(ValueError):
            verify_evidence(self.output.replace("Root two\n  Pass  status\n  Pass  payload\n", ""), self.cases)

    def test_failed_or_missing_total(self):
        for output in (self.output.replace("| assertions | 4 | 0 |", "| assertions | 4 | 1 |"),
                       self.output.replace("| requests | 2 | 0 |", ""),
                       self.output + "| assertions | 4 | 0 |\n"):
            with self.subTest(output=output), self.assertRaises(ValueError):
                verify_evidence(output, self.cases)

    def test_actual_collection_names(self):
        root = Path(__file__).resolve().parents[4]
        cases = expected_cases(root / "postman/collections/merchant-store-contract")
        self.assertEqual(len(cases), 10)
        self.assertEqual(set(cases["A own detail"]), {"contract status", "exact fixture payload", "no-store", "JSON content type"})

    def test_contract_inventory_and_static_path_precedence(self):
        root = Path(__file__).resolve().parents[4]
        operations = contract_operations(root / "backend/contracts/http/openapi.json")
        merchant = case_operations(root / "postman/collections/merchant-store-contract", operations)
        product = case_operations(root / "postman/collections/product-contract", operations)
        self.assertEqual(product["Captain task board"]["operationId"], "ListCaptainTasks")
        self.assertEqual(product["Committed settlement replay"]["operationId"], "SettleOrderByPolicy")
        self.assertEqual(product["Customer checkout receipt"]["operationId"], "GetCustomerOrderRequest")
        self.assertEqual(product["Inventory older movements"]["operationId"], "ListStoreItemStockMovements")
        self.assertEqual(product["Merchant branch directory"]["operationId"], "ListStoreBranches")
        self.assertEqual(product["Committed settlement receipt"]["operationId"], "GetOrderSettlement")
        self.assertEqual(len({v["operationId"] for v in [*merchant.values(), *product.values()]}), 19)

    def test_query_bearing_cases_match_declared_parameters(self):
        operations = {"List": ("GET", "/items", {"200": {}}, {"before": True, "pageSize": False})}
        with tempfile.TemporaryDirectory() as directory:
            collection = Path(directory)
            request = collection / "list.request.yaml"
            def check_case(query):
                request.write_text('$kind: http-request\nurl: "{{baseUrl}}/items'+query+'"\nmethod: GET\n'
                                   '      pm.test("contract status", () => pm.response.to.have.status(200));\n')
                return case_operations(collection, operations)
            self.assertEqual(check_case("?before={{anchor}}&pageSize=20")["list"]["operationId"], "List")
            for query in ("", "?x=1", "?before=1&before=2", "?before=1&q=2", "?before", "?before=1#fragment"):
                with self.subTest(query=query), self.assertRaises(ValueError):
                    check_case(query)

    def test_contract_rejects_drift(self):
        operations = {"List": ("GET", "/stores", {"200": {}}, {})}
        template = '$kind: http-request\nurl: "{{baseUrl}}/stores"\nmethod: GET\n'
        template += '      pm.test("contract status", () => pm.response.to.have.status(200));\n'
        with tempfile.TemporaryDirectory() as directory:
            collection = Path(directory)
            request = collection / "list.request.yaml"
            request.write_text(template)
            self.assertEqual(case_operations(collection, operations)["list"]["operationId"], "List")
            for old, new in (("/stores", "/unknown"), ("method: GET", "method: POST"), ("status(200)", "status(201)")):
                with self.subTest(new=new), self.assertRaises(ValueError):
                    request.write_text(template.replace(old, new))
                    case_operations(collection, operations)
